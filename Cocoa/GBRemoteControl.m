#import "GBRemoteControl.h"
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <poll.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
#import <stdatomic.h>

#define PROTOCOL_VERSION 1 // A controlling connection (plain HELLO)
#define WATCH_PROTOCOL_VERSION 2 // A watch-only connection (HELLO watch, remote-watch-mode.md D19)
#define POLL_INTERVAL_MS 100 // D10: how often the socket thread checks for a stopped loop
#define MAX_LINE_LENGTH 256
#define MAX_READ_LENGTH 4096
#define MAX_PENDING_OUTPUT (1024 * 1024)

/* A connection's mode is fixed by its first line (remote-watch-mode.md D16). */
typedef enum {
    GB_REMOTE_MODE_NONE, // Connected, first line not seen yet: holds nothing (D17)
    GB_REMOTE_MODE_CONTROL, // HELLO: owns the keypad (D7)
    GB_REMOTE_MODE_WATCH, // HELLO watch: reads only; local input stays live (D17)
} GB_remote_mode_t;

/* Only one document may hold the port (D9). Guarded by @synchronized on the class. */
static __weak GBRemoteControl *portHolder;

@implementation GBRemoteControl
{
    NSThread *_thread;
    dispatch_semaphore_t _threadExited;
    atomic_bool _closing;
    atomic_bool _controlling; // Mirrors _mode == CONTROL, readable from any thread without the lock
    atomic_bool _watching; // Mirrors _mode == WATCH, likewise
    atomic_bool _holdLoop; // Mirrors _remotePaused && !_waiting, checked before every GB_run

    int _listenFD;
    int _clientFD;
    int _wakeFDs[2];
    NSMutableData *_input; // Socket thread only
    bool _frameEnded; // Emulation thread only

    /* Everything below is guarded by _lock. Only one owner executes and answers the
       queue at a time: the run loop while it's live, otherwise the socket thread (D10). */
    NSCondition *_lock;
    NSMutableArray<NSString *> *_queue;
    NSMutableData *_output;
    bool _closeAfterFlush;
    GB_remote_mode_t _mode; // Written by the socket thread only
    bool _loopLive;
    uint64_t _frames;
    uint8_t _keyMask;
    bool _releaseKeys; // A client disconnected; the emulation thread still has to clear the keypad
    bool _remotePaused;
    bool _waiting; // A WAIT or STEP is pending; the queue is blocked behind it (D4)
    unsigned _waitRemaining;
    GB_gameboy_t *_gb; // Set while the loop is live, so the socket thread can see a debugger stop (D10)
}

+ (instancetype)remoteControlIfEnabled
{
    NSInteger port = [[NSUserDefaults standardUserDefaults] integerForKey:@"GBRemoteControlPort"];
    if (port <= 0 || port > 0xFFFF) return nil;

    @synchronized (self) {
        if (portHolder) return nil;
        GBRemoteControl *remote = [[self alloc] initWithPort:port];
        portHolder = remote;
        return remote;
    }
}

- (instancetype)initWithPort:(NSInteger)port
{
    self = [super init];
    if (!self) return nil;

    _clientFD = -1;
    _wakeFDs[0] = _wakeFDs[1] = -1;
    _listenFD = socket(AF_INET, SOCK_STREAM, 0);
    if (_listenFD < 0) {
        NSLog(@"Remote control: socket() failed: %s", strerror(errno));
        return nil;
    }
    int one = 1;
    setsockopt(_listenFD, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in address = {0,};
    address.sin_len = sizeof(address);
    address.sin_family = AF_INET;
    address.sin_port = htons(port);
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK); // D3: loopback only
    if (bind(_listenFD, (struct sockaddr *)&address, sizeof(address)) || listen(_listenFD, 2)) {
        NSLog(@"Remote control: can't listen on 127.0.0.1:%ld: %s", (long)port, strerror(errno));
        close(_listenFD);
        return nil;
    }
    /* Non-blocking, so a connection that vanishes between poll() and accept() makes
       accept() fail with EAGAIN instead of blocking the socket thread */
    fcntl(_listenFD, F_SETFL, O_NONBLOCK);

    if (pipe(_wakeFDs)) {
        NSLog(@"Remote control: pipe() failed: %s", strerror(errno));
        close(_listenFD);
        return nil;
    }
    fcntl(_wakeFDs[0], F_SETFL, O_NONBLOCK);
    fcntl(_wakeFDs[1], F_SETFL, O_NONBLOCK);

    _input = [NSMutableData data];
    _lock = [[NSCondition alloc] init];
    _queue = [NSMutableArray array];
    _output = [NSMutableData data];
    _threadExited = dispatch_semaphore_create(0);
    _thread = [[NSThread alloc] initWithTarget:self selector:@selector(socketThread) object:nil];
    _thread.name = @"SameBoy remote control";
    [_thread start];
    return self;
}

- (void)close
{
    if (_closing) return;
    _closing = true;
    if (!_thread) return; // init failed before the listener started
    [self wake];
    dispatch_semaphore_wait(_threadExited, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC));
    @synchronized ([GBRemoteControl class]) {
        if (portHolder == self) {
            portHolder = nil;
        }
    }
}

- (void)dealloc
{
    [self close];
    /* The wake pipe is closed only here: the emulation thread may still call -wake
       after -close (until -[Document stop] returns), and it holds a strong reference
       while it does, so no writer can remain once we're deallocated. */
    if (_wakeFDs[0] >= 0) close(_wakeFDs[0]);
    if (_wakeFDs[1] >= 0) close(_wakeFDs[1]);
}

- (bool)clientControlling
{
    return _controlling;
}

- (bool)clientWatching
{
    return _watching;
}

#pragma mark - Emulation thread

- (void)vblank
{
    _frameEnded = true;
}

- (uint64_t)frameCount
{
    return _frames;
}

- (void)runLoopStarted:(GB_gameboy_t *)gb
{
    [_lock lock];
    _loopLive = true;
    _gb = gb;
    _frameEnded = false;
    // D7: anything queued while stopped, KEYS included, takes effect before the first frame
    [self executeQueueLocked:gb];
    [_lock unlock];
}

- (void)frameBoundary:(GB_gameboy_t *)gb
{
    if (!_frameEnded) return;
    _frameEnded = false;
    /* The emulation thread never drains a pool of its own, so without this every
       command's autoreleased words, replies and data would live until the window closes. */
    @autoreleasepool {
        [_lock lock];
        _frames++;
        if (_waiting && !--_waitRemaining) {
            // A WAIT or STEP completed; after a STEP the loop holds again (D8)
            _waiting = false;
            [self updateHoldLocked];
            [self appendReplyLocked:[self frameReplyLocked]];
            [self wake]; // Even if nothing else is queued behind it
        }
        [self executeQueueLocked:gb];
        [_lock unlock];
    }
}

- (bool)waitIfPaused:(GB_gameboy_t *)gb
{
    if (!_holdLoop) return false;
    @autoreleasepool { // As in -frameBoundary:; this also frees the NSDate every 10 ms while paused
        [_lock lock];
        if (_remotePaused && !_waiting) {
            [_lock waitUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        }
        // Paused at a frame boundary, so commands (READs, KEYS, STEP, RESUME) run here (D7, D8)
        [self executeQueueLocked:gb];
        [_lock unlock];
    }
    return true;
}

- (void)runLoopStopped
{
    [_lock lock];
    _loopLive = false;
    _gb = NULL;
    [self failPendingWaitLocked];
    [_lock unlock];
    [self wake]; // The socket thread owns the queue from here on
}

/* D10: a pending WAIT or STEP can't complete while emulation isn't running. */
- (void)failPendingWaitLocked
{
    if (!_waiting) return;
    _waiting = false;
    [self updateHoldLocked];
    [self appendReplyLocked:@"ERR not running"];
}

- (void)updateHoldLocked
{
    _holdLoop = _remotePaused && !_waiting;
}

#pragma mark - Socket thread

- (void)wake
{
    char byte = 0;
    write(_wakeFDs[1], &byte, 1);
}

- (void)socketThread
{
    while (!_closing) @autoreleasepool { // Drained every pass: an NSThread has no run loop to do it
        struct pollfd fds[3] = {
            {.fd = _listenFD, .events = POLLIN},
            {.fd = _wakeFDs[0], .events = POLLIN},
            {.fd = _clientFD, .events = 0},
        };
        nfds_t count = 2;
        if (_clientFD >= 0) {
            [_lock lock];
            fds[2].events = POLLIN | (_output.length? POLLOUT : 0);
            [_lock unlock];
            count = 3;
        }
        poll(fds, count, POLL_INTERVAL_MS);
        if (_closing) break;

        if (fds[1].revents & POLLIN) {
            char buffer[64];
            while (read(_wakeFDs[0], buffer, sizeof(buffer)) > 0);
        }
        if (fds[0].revents & POLLIN) {
            [self acceptClient];
        }
        if (count == 3 && (fds[2].revents & (POLLIN | POLLHUP | POLLERR))) {
            [self readClient];
        }

        [self answerIfLoopNotLive];
        [self flushOutput];
    }

    [self disconnectClient];
    close(_listenFD);
    dispatch_semaphore_signal(_threadExited);
}

- (void)acceptClient
{
    int fd = accept(_listenFD, NULL, NULL);
    if (fd < 0) return;
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
    fcntl(fd, F_SETFL, O_NONBLOCK); // The socket thread must never block on a client

    if (_clientFD >= 0) {
        // D3: one client at a time
        static const char busy[] = "ERR busy\n";
        write(fd, busy, sizeof(busy) - 1);
        close(fd);
        return;
    }

    /* The connection holds nothing until its first line sets its mode (D17). A pending
       _releaseKeys from a previous controller is deliberately left set: if it were
       cleared here, a watcher connecting before the next drain would leave that
       controller's mask in the core and bounce emulation off for its whole session. */
    [_lock lock];
    _clientFD = fd;
    _mode = GB_REMOTE_MODE_NONE;
    _closeAfterFlush = false;
    _keyMask = 0;
    [_queue removeAllObjects];
    _output.length = 0;
    [_lock unlock];
    _input.length = 0;
}

- (void)disconnectClient
{
    if (_clientFD < 0) return;
    [_lock lock];
    close(_clientFD);
    _clientFD = -1;
    bool hadMode = _mode != GB_REMOTE_MODE_NONE;
    if (_mode == GB_REMOTE_MODE_CONTROL) {
        // D7: a controller's disconnect releases every key. A watcher's touches nothing (D17).
        _releaseKeys = true;
    }
    _mode = GB_REMOTE_MODE_NONE;
    _controlling = false;
    _watching = false;
    [_queue removeAllObjects];
    _output.length = 0;
    _closeAfterFlush = false;
    _keyMask = 0;
    // D8: disconnecting resumes the game
    _remotePaused = false;
    _waiting = false;
    [self updateHoldLocked];
    [_lock signal];
    [_lock unlock];
    _input.length = 0;
    if (hadMode && self.connectionChanged) self.connectionChanged();
}

- (void)readClient
{
    uint8_t buffer[1024];
    ssize_t length = read(_clientFD, buffer, sizeof(buffer));
    if (length == 0 || (length < 0 && errno != EAGAIN && errno != EINTR)) {
        [self disconnectClient];
        return;
    }
    if (length < 0) return;
    [_input appendBytes:buffer length:length];

    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    while (true) {
        const uint8_t *bytes = _input.bytes;
        const uint8_t *newline = memchr(bytes, '\n', _input.length);
        if (!newline) break;
        size_t lineLength = newline - bytes;
        size_t trimmedLength = lineLength;
        if (trimmedLength && bytes[trimmedLength - 1] == '\r') {
            trimmedLength--;
        }
        NSString *line = [[NSString alloc] initWithBytes:bytes length:trimmedLength encoding:NSASCIIStringEncoding];
        [_input replaceBytesInRange:NSMakeRange(0, lineLength + 1) withBytes:NULL length:0];
        if (!line || line.length > MAX_LINE_LENGTH) {
            [self disconnectClient];
            return;
        }
        if (_mode == GB_REMOTE_MODE_NONE) {
            /* D3, as amended by remote-watch-mode.md D16: anything but HELLO or
               HELLO watch first closes the connection with no reply and nothing
               executed, which defeats cross-protocol requests (HTTP, etc.) */
            bool watch = [line isEqualToString:@"HELLO watch"];
            if (!watch && ![line isEqualToString:@"HELLO"]) {
                [self disconnectClient];
                return;
            }
            /* The mode, and with it the keypad (D7, D17) and the title (D18), is set
               here, at the HELLO. A controller's mask applies from the next drain. */
            [_lock lock];
            _mode = watch? GB_REMOTE_MODE_WATCH : GB_REMOTE_MODE_CONTROL;
            _controlling = !watch;
            _watching = watch;
            [_lock unlock];
            if (self.connectionChanged) self.connectionChanged();
        }
        [lines addObject:line];
    }
    if (_input.length > MAX_LINE_LENGTH) {
        [self disconnectClient];
        return;
    }

    if (lines.count) {
        [_lock lock];
        [_queue addObjectsFromArray:lines];
        [_lock signal]; // D8: wakes a remote-paused run loop
        [_lock unlock];
    }
}

- (void)flushOutput
{
    if (_clientFD < 0) return;
    [_lock lock];
    if (_output.length) {
        ssize_t written = write(_clientFD, _output.bytes, _output.length);
        if (written > 0) {
            [_output replaceBytesInRange:NSMakeRange(0, written) withBytes:NULL length:0];
        }
        else if (written < 0 && errno != EAGAIN && errno != EINTR) {
            [_lock unlock];
            [self disconnectClient];
            return;
        }
    }
    bool shouldClose = (_closeAfterFlush && !_output.length) || _output.length > MAX_PENDING_OUTPUT;
    [_lock unlock];
    if (shouldClose) {
        [self disconnectClient];
    }
}

/* D10: while the run loop isn't live, the socket thread answers everything queued,
   in order. Frame-dependent commands reply ERR not running. A debugger stop counts as
   not running: the emulation thread is then blocked inside GB_run and can't drain. */
- (void)answerIfLoopNotLive
{
    [_lock lock];
    if (!_loopLive || (_gb && GB_debugger_is_stopped(_gb))) {
        [self failPendingWaitLocked];
        [self executeQueueLocked:NULL];
    }
    [_lock unlock];
}

#pragma mark - Commands

- (void)appendReplyLocked:(NSString *)reply
{
    [_output appendData:[[reply stringByAppendingString:@"\n"] dataUsingEncoding:NSASCIIStringEncoding]];
}

/* Must be called with _lock held, by the queue's current owner (D10). gb is NULL when
   the socket thread is the owner, i.e. when emulation isn't running. */
- (void)executeQueueLocked:(GB_gameboy_t *)gb
{
    size_t outputLength = _output.length;
    while (_queue.count && !_closeAfterFlush && !_waiting) {
        NSString *line = _queue.firstObject;
        [_queue removeObjectAtIndex:0];
        NSString *reply = [self replyForLineLocked:line gb:gb];
        if (reply) {
            [self appendReplyLocked:reply];
        }
    }
    if (gb) {
        [self applyKeysLocked:gb];
    }
    if (_output.length != outputLength) {
        [self wake];
    }
}

/* D7: while a controlling client is connected the remote mask is the only writer of key
   state, so it's re-applied at every drain, which also overrides any local write that
   slipped in. A watcher never touches the keypad (D17). */
- (void)applyKeysLocked:(GB_gameboy_t *)gb
{
    if (_mode == GB_REMOTE_MODE_CONTROL) {
        /* No switch-bounce emulation while the remote holds the keypad: a changed key
           would otherwise flicker for ~0xFFF cycles, and games that read the joypad in
           their vblank handler would see the previous mask on a STEP's first frame (D7).
           Cocoa never changes this setting, so it's simply turned back on on release. */
        GB_set_emulate_joypad_bouncing(gb, false);
        GB_set_use_faux_analog_inputs(gb, 0, false);
        GB_set_key_mask(gb, (GB_key_mask_t)_keyMask);
        /* GBView ignores local input for every player while connected, so players 1-3
           (SGB multiplayer) are held released rather than left with stale keys. */
        for (unsigned player = 1; player < GB_get_player_count(gb); player++) {
            GB_set_use_faux_analog_inputs(gb, player, false);
            GB_set_key_mask_for_player(gb, 0, player);
        }
    }
    else if (_releaseKeys) {
        GB_set_key_mask(gb, 0);
        GB_set_emulate_joypad_bouncing(gb, true);
        _releaseKeys = false;
    }
}

static bool parse_hex(NSString *string, unsigned max, unsigned *out)
{
    if (string.length == 0 || string.length > 8) return false;
    unsigned value = 0;
    for (unsigned i = 0; i < string.length; i++) {
        unichar c = [string characterAtIndex:i];
        unsigned digit;
        if (c >= '0' && c <= '9') digit = c - '0';
        else if (c >= 'A' && c <= 'F') digit = c - 'A' + 10;
        else if (c >= 'a' && c <= 'f') digit = c - 'a' + 10;
        else return false;
        value = value * 16 + digit;
    }
    if (value > max) return false;
    *out = value;
    return true;
}

static bool parse_decimal(NSString *string, unsigned min, unsigned max, unsigned *out)
{
    if (string.length == 0 || string.length > 9) return false;
    unsigned value = 0;
    for (unsigned i = 0; i < string.length; i++) {
        unichar c = [string characterAtIndex:i];
        if (c < '0' || c > '9') return false;
        value = value * 10 + (c - '0');
    }
    if (value < min || value > max) return false;
    *out = value;
    return true;
}

static NSString *hex_reply(const uint8_t *bytes, unsigned length)
{
    static const char digits[] = "0123456789ABCDEF";
    char *buffer = malloc(3 + length * 2 + 1);
    if (!buffer) return @"ERR out of memory";
    memcpy(buffer, "OK ", 3);
    for (unsigned i = 0; i < length; i++) {
        buffer[3 + i * 2] = digits[bytes[i] >> 4];
        buffer[3 + i * 2 + 1] = digits[bytes[i] & 0xF];
    }
    buffer[3 + length * 2] = 0;
    NSString *ret = @(buffer);
    free(buffer);
    return ret;
}

- (NSString *)frameReplyLocked
{
    return [NSString stringWithFormat:@"OK %llu", _frames];
}

/* Returns nil when the reply is deferred (WAIT). */
- (NSString *)replyForLineLocked:(NSString *)line gb:(GB_gameboy_t *)gb
{
    NSArray<NSString *> *words = [line componentsSeparatedByString:@" "];
    NSString *command = words.firstObject;
    NSUInteger argc = words.count - 1;

    bool watching = _mode == GB_REMOTE_MODE_WATCH;
    if ([command isEqualToString:@"HELLO"]) {
        // The mode can't change after the first line (D16)
        if (argc == 0 && !watching) {
            return [NSString stringWithFormat:@"OK sameboy-remote %u", PROTOCOL_VERSION];
        }
        if (argc == 1 && [words[1] isEqualToString:@"watch"] && watching) {
            return [NSString stringWithFormat:@"OK sameboy-remote %u watch", WATCH_PROTOCOL_VERSION];
        }
        return @"ERR bad argument";
    }
    if ([command isEqualToString:@"RECORD"]) {
        /* frame-recording D28: for controllers and watchers alike, and always answerable
           (D10 amended). It reads the game and changes none of its state. */
        if (!self.recordCommand) return @"ERR unknown command";
        return self.recordCommand([words subarrayWithRange:NSMakeRange(1, argc)]);
    }
    if (watching && [@[@"KEYS", @"PAUSE", @"RESUME", @"STEP"] containsObject:command]) {
        // D16: a watcher can't touch the game; arguments aren't checked
        return @"ERR watch only";
    }
    if ([command isEqualToString:@"FRAME"] && argc == 0) {
        // D11: gb is NULL exactly when the socket thread answers, i.e. when not running (D10)
        const char *state = !gb? "stopped" : _remotePaused? "paused" : "running";
        return [NSString stringWithFormat:@"OK %llu %s", _frames, state];
    }
    if ([command isEqualToString:@"KEYS"]) {
        unsigned mask;
        if (argc != 1 || !parse_hex(words[1], 0xFF, &mask)) return @"ERR bad argument";
        _keyMask = mask;
        return @"OK";
    }
    if ([command isEqualToString:@"PAUSE"] && argc == 0) {
        // D8: the loop holds before its next GB_run, i.e. at this frame boundary
        _remotePaused = true;
        [self updateHoldLocked];
        return [self frameReplyLocked];
    }
    if ([command isEqualToString:@"RESUME"] && argc == 0) {
        _remotePaused = false;
        [self updateHoldLocked];
        [_lock signal];
        return [self frameReplyLocked];
    }
    if ([command isEqualToString:@"BYE"] && argc == 0) {
        _keyMask = 0;
        _remotePaused = false;
        [self updateHoldLocked];
        _closeAfterFlush = true;
        [_lock signal];
        return @"OK";
    }

    /* Frame-dependent commands: validate arguments first, then D10's "not running" */
    if ([command isEqualToString:@"WAIT"] || [command isEqualToString:@"STEP"]) {
        unsigned n;
        if (argc != 1 || !parse_decimal(words[1], 1, 1000000, &n)) return @"ERR bad argument";
        if (!gb) return @"ERR not running";
        bool isWait = [command isEqualToString:@"WAIT"];
        if (isWait && _remotePaused) return @"ERR paused";
        if (!isWait && !_remotePaused) return @"ERR not paused";
        /* WAIT counts n frames while running; STEP lets exactly n frames run from a
           pause, then holds again (D8). Either blocks the queue until it replies (D4). */
        _waiting = true;
        _waitRemaining = n;
        [self updateHoldLocked];
        return nil;
    }
    if ([command isEqualToString:@"READ"]) {
        unsigned address, length;
        if (argc != 2 ||
            !parse_hex(words[1], 0xFFFF, &address) ||
            !parse_decimal(words[2], 1, MAX_READ_LENGTH, &length) ||
            address + length > 0x10000) {
            return @"ERR bad argument";
        }
        if (!gb) return @"ERR not running";
        uint8_t bytes[MAX_READ_LENGTH];
        for (unsigned i = 0; i < length; i++) {
            bytes[i] = GB_safe_read_memory(gb, address + i);
        }
        return hex_reply(bytes, length);
    }
    if ([command isEqualToString:@"READ_DIRECT"]) {
        static const struct {
            const char *name;
            GB_direct_access_t access;
        } regions[] = {
            {"cart_ram", GB_DIRECT_ACCESS_CART_RAM},
            {"wram", GB_DIRECT_ACCESS_RAM},
            {"vram", GB_DIRECT_ACCESS_VRAM},
            {"hram", GB_DIRECT_ACCESS_HRAM},
            {"oam", GB_DIRECT_ACCESS_OAM},
        };
        unsigned offset, length;
        int region = -1;
        if (argc == 3) {
            for (unsigned i = 0; i < sizeof(regions) / sizeof(regions[0]); i++) {
                if (strcmp(words[1].UTF8String, regions[i].name) == 0) {
                    region = i;
                }
            }
        }
        if (region < 0 ||
            !parse_hex(words[2], 0xFFFFFF, &offset) ||
            !parse_decimal(words[3], 1, MAX_READ_LENGTH, &length)) {
            return @"ERR bad argument";
        }
        if (!gb) return @"ERR not running";
        size_t size = 0;
        const uint8_t *data = GB_get_direct_access(gb, regions[region].access, &size, NULL);
        // D6: bounded by the region's real size, which varies with the model and cartridge
        if (!data || offset >= size || length > size - offset) return @"ERR bad argument";
        return hex_reply(data + offset, length);
    }

    if ([@[@"FRAME", @"PAUSE", @"RESUME", @"BYE"] containsObject:command]) {
        return @"ERR bad argument";
    }
    return @"ERR unknown command";
}

@end
