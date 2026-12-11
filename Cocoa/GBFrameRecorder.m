#import "GBFrameRecorder.h"
#import <zlib.h>
#import <stdatomic.h>
#import <pthread.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>

#define FORMAT_VERSION 1
#define PIXEL_FORMAT_RGB888 1
#define HEADER_FLAG_NUMBERED_BY_PORT 1
#define HEADER_FLAG_AUDIO 2
#define RECORD_KIND_PICTURE 0
#define RECORD_KIND_SAME 1 // Same picture as the previous record (D21)
#define RECORD_FLAG_LCD_OFF 2
#define MAX_BACKLOG 600 // Frames queued for writing before the recording gives up (D25)
#define COMPRESSION_LEVEL 6
/* A WAV's sizes are 32-bit: stop before the RIFF size would wrap, about 3.1 hours at
   96 kHz (D27). The recording then reports `audio limit`, and a client starts another. */
#define MAX_WAV_DATA_BYTES (0xFFFFFFFFull - 36)

static void put16(uint8_t *p, uint16_t v) { p[0] = v; p[1] = v >> 8; }
static void put32(uint8_t *p, uint32_t v) { put16(p, v); put16(p + 2, v >> 16); }
static void put64(uint8_t *p, uint64_t v) { put32(p, (uint32_t)v); put32(p + 4, v >> 32); }

/* A 16-bit stereo PCM WAV header; the sizes are filled in when the recording stops. */
static void wav_header(uint8_t *header, unsigned sampleRate, uint32_t dataBytes)
{
    memcpy(header, "RIFF", 4);
    put32(header + 4, 36 + dataBytes);
    memcpy(header + 8, "WAVEfmt ", 8);
    put32(header + 16, 16); // fmt chunk size
    put16(header + 20, 1); // PCM
    put16(header + 22, 2); // Channels
    put32(header + 24, sampleRate);
    put32(header + 28, sampleRate * 4); // Bytes per second
    put16(header + 32, 4); // Bytes per sample frame
    put16(header + 34, 16); // Bits per sample
    memcpy(header + 36, "data", 4);
    put32(header + 40, dataBytes);
}

static FILE *create_file(NSString *path, bool overwrite, NSString **error)
{
    // D26: a recording started from the port never replaces an existing file
    int fd = open(path.fileSystemRepresentation, O_WRONLY | O_CREAT | (overwrite? O_TRUNC : O_EXCL), 0644);
    if (fd < 0) {
        *error = errno == EEXIST? @"exists" : [NSString stringWithFormat:@"write %s", strerror(errno)];
        return NULL;
    }
    FILE *file = fdopen(fd, "wb");
    if (!file) {
        *error = [NSString stringWithFormat:@"write %s", strerror(errno)];
        close(fd);
        unlink(path.fileSystemRepresentation); // Empty now, so a retry under this name isn't refused as `exists`
    }
    return file;
}

@implementation GBFrameRecorder
{
    dispatch_queue_t _queue; // The writer (D25); owns _file and _wavFile while a recording runs
    FILE *_file;
    FILE *_wavFile;
    unsigned _wavSampleRate;
    uint64_t _samplesWritten; // Writer queue only: the count each record carries (D27)
    atomic_bool _recording;
    atomic_int _backlog;
    atomic_ullong _records;

    /* Guarded by _mutex: start and stop against the emulation thread's commits. */
    pthread_mutex_t _mutex;
    bool _active;
    NSString *_path;
    NSString *_stopReason;
    uint64_t _firstFrame;
    bool _numberedByPort;
    NSData *_seed;
    unsigned _seedWidth, _seedHeight;

    /* Emulation thread only. */
    uint64_t _nextFrame;
    bool _wrotePicture;
    bool _pending;
    uint8_t _pendingKind;
    uint8_t _pendingFlags;
    unsigned _pendingWidth, _pendingHeight;
    NSMutableData *_pendingPixels;
    bool _recordingAudio;
    bool _loopLive; // The single-core run loop, the only one that counts frames, is running
    unsigned _sampleRate;
    NSMutableData *_pendingAudio; // Samples since the last record
}

- (instancetype)init
{
    self = [super init];
    if (!self) return nil;
    _queue = dispatch_queue_create("SameBoy frame recorder", DISPATCH_QUEUE_SERIAL);
    pthread_mutex_init(&_mutex, NULL);
    _pendingPixels = [NSMutableData data];
    _pendingAudio = [NSMutableData data];
    return self;
}

- (void)dealloc
{
    [self stop];
    pthread_mutex_destroy(&_mutex);
}

- (bool)recording
{
    return _recording;
}

- (uint64_t)records
{
    return _records;
}

- (NSString *)path
{
    pthread_mutex_lock(&_mutex);
    NSString *ret = _path;
    pthread_mutex_unlock(&_mutex);
    return ret;
}

- (NSString *)stopReason
{
    pthread_mutex_lock(&_mutex);
    NSString *ret = _stopReason;
    pthread_mutex_unlock(&_mutex);
    return ret;
}

- (uint64_t)firstFrame
{
    pthread_mutex_lock(&_mutex);
    uint64_t ret = _firstFrame;
    pthread_mutex_unlock(&_mutex);
    return ret;
}

- (NSString *)startWithPath:(NSString *)path
                  audioPath:(NSString *)audioPath
                 sampleRate:(unsigned)sampleRate
                  overwrite:(bool)overwrite
                 firstFrame:(uint64_t)firstFrame
             numberedByPort:(bool)numberedByPort
                       seed:(const uint32_t *)seed
                      width:(unsigned)width
                     height:(unsigned)height
{
    pthread_mutex_lock(&_mutex);
    if (_active) {
        pthread_mutex_unlock(&_mutex);
        return @"busy";
    }
    if (audioPath && !sampleRate) {
        pthread_mutex_unlock(&_mutex);
        return @"write no audio output";
    }
    NSString *error = nil;
    FILE *file = create_file(path, overwrite, &error);
    if (!file) {
        pthread_mutex_unlock(&_mutex);
        return error;
    }
    FILE *wavFile = NULL;
    if (audioPath) {
        wavFile = create_file(audioPath, overwrite, &error);
        if (!wavFile) {
            fclose(file);
            unlink(path.fileSystemRepresentation); // Created just now, so nothing is lost
            pthread_mutex_unlock(&_mutex);
            return error;
        }
    }

    uint8_t header[32] = {0,};
    memcpy(header, "SBFRAMES", 8);
    put32(header + 8, FORMAT_VERSION);
    put32(header + 12, (numberedByPort? HEADER_FLAG_NUMBERED_BY_PORT : 0) | (wavFile? HEADER_FLAG_AUDIO : 0));
    put64(header + 16, firstFrame);
    put32(header + 24, PIXEL_FORMAT_RGB888);
    uint8_t wavHeader[44];
    wav_header(wavHeader, sampleRate, 0);
    if (fwrite(header, sizeof(header), 1, file) != 1 ||
        (wavFile && fwrite(wavHeader, sizeof(wavHeader), 1, wavFile) != 1)) {
        NSString *reason = [NSString stringWithFormat:@"write %s", strerror(errno)];
        // Created just now: remove them, so a retry under the same name isn't refused as `exists`
        fclose(file);
        unlink(path.fileSystemRepresentation);
        if (wavFile) {
            fclose(wavFile);
            unlink(audioPath.fileSystemRepresentation);
        }
        pthread_mutex_unlock(&_mutex);
        return reason;
    }
    dispatch_sync(_queue, ^{
        _file = file;
        _wavFile = wavFile;
        _wavSampleRate = sampleRate;
        _samplesWritten = 0;
    });

    _active = true;
    _path = path;
    _stopReason = nil;
    _firstFrame = firstFrame;
    _numberedByPort = numberedByPort;
    _seed = seed? [NSData dataWithBytes:seed length:width * height * sizeof(*seed)] : nil;
    _seedWidth = width;
    _seedHeight = height;
    _nextFrame = firstFrame;
    _wrotePicture = false;
    _pending = false;
    _recordingAudio = wavFile != NULL;
    _sampleRate = sampleRate;
    _pendingAudio.length = 0;
    _backlog = 0;
    _records = 0;
    _recording = true;
    pthread_mutex_unlock(&_mutex);

    if (self.stateChanged) self.stateChanged();
    return nil;
}

- (uint64_t)stop
{
    pthread_mutex_lock(&_mutex);
    if (!_active) {
        pthread_mutex_unlock(&_mutex);
        return _records;
    }
    _active = false;
    _recording = false;
    _seed = nil;
    pthread_mutex_unlock(&_mutex);

    // Every record queued before this point is written first
    __block NSString *closeError = nil;
    dispatch_sync(_queue, ^{
        closeError = [self closeFile];
    });
    if (closeError) {
        // Finishing the files failed: the recording may be incomplete, so say so (D29)
        pthread_mutex_lock(&_mutex);
        _stopReason = closeError;
        pthread_mutex_unlock(&_mutex);
    }
    if (self.stateChanged) self.stateChanged();
    return _records;
}

/* Writer queue only. Flushes and closes both files; returns an error message if any
   of it failed, since buffered data reaches the disk only here. */
- (NSString *)closeFile
{
    NSString *error = nil;
    if (_file) {
        if (fclose(_file)) {
            error = [NSString stringWithFormat:@"write %s", strerror(errno)];
        }
        _file = NULL;
    }
    if (_wavFile) {
        // D27: the header's sizes are known only now
        uint8_t header[44];
        wav_header(header, _wavSampleRate, (uint32_t)(_samplesWritten * 4));
        if (fseek(_wavFile, 0, SEEK_SET) || fwrite(header, sizeof(header), 1, _wavFile) != 1) {
            error = error ?: [NSString stringWithFormat:@"write %s", strerror(errno)];
        }
        if (fclose(_wavFile)) {
            error = error ?: [NSString stringWithFormat:@"write %s", strerror(errno)];
        }
        _wavFile = NULL;
    }
    return error;
}

/* Writer queue only: a write failed, so the recording stops by itself (D25). */
- (void)failWithReason:(NSString *)reason
{
    pthread_mutex_lock(&_mutex);
    bool wasActive = _active;
    if (wasActive) {
        _active = false;
        _recording = false;
        _stopReason = reason;
        _seed = nil;
    }
    pthread_mutex_unlock(&_mutex);
    [self closeFile]; // Already failing; the first reason is the one reported
    if (wasActive) {
        NSLog(@"Frame recording stopped: %@", reason);
        if (self.stateChanged) self.stateChanged();
    }
}

#pragma mark - Emulation thread

- (void)loopStarted
{
    _loopLive = true;
    _pending = false;
    _pendingAudio.length = 0;
}

- (void)loopStopped
{
    _loopLive = false;
}

- (void)audioSample:(const GB_sample_t *)sample
{
    /* Only while the single-core loop runs: it's the only one that commits frames, and
       the only place this buffer drains, so linked play would otherwise grow it forever */
    if (!_recording || !_recordingAudio || !_loopLive) return;
    [_pendingAudio appendBytes:sample length:sizeof(*sample)]; // 16-bit left, right: little-endian on every Mac
}

- (void)vblank:(GB_vblank_type_t)type pixels:(const uint32_t *)pixels width:(unsigned)width height:(unsigned)height
{
    if (!_recording) return;
    _pending = true;
    _pendingFlags = type == GB_VBLANK_TYPE_LCD_OFF? RECORD_FLAG_LCD_OFF : 0;
    /* D21: REPEAT keeps the previous picture on screen, and a SKIPPED_FRAME isn't
       rendered at all, so neither has a new picture */
    if (type == GB_VBLANK_TYPE_REPEAT || type == GB_VBLANK_TYPE_SKIPPED_FRAME) {
        _pendingKind = RECORD_KIND_SAME;
        return;
    }
    _pendingKind = RECORD_KIND_PICTURE;
    _pendingWidth = width;
    _pendingHeight = height;
    _pendingPixels.length = width * height * sizeof(*pixels);
    memcpy(_pendingPixels.mutableBytes, pixels, _pendingPixels.length);
}

- (void)frameEnded:(uint64_t)portFrame sampleRate:(unsigned)sampleRate
{
    if (!_pending) return;
    _pending = false;

    pthread_mutex_lock(&_mutex);
    if (!_active) {
        pthread_mutex_unlock(&_mutex);
        return;
    }
    if (_recordingAudio && sampleRate != _sampleRate) {
        pthread_mutex_unlock(&_mutex);
        dispatch_async(_queue, ^{
            [self failWithReason:@"sample rate changed"];
        });
        return;
    }
    NSData *audio = nil;
    if (_recordingAudio) {
        audio = [_pendingAudio copy];
        _pendingAudio.length = 0;
    }
    // D22: the port's FRAME number for this frame, or a count from the recording's start
    uint64_t number = _numberedByPort? portFrame : _nextFrame;
    _nextFrame = number + 1;

    uint8_t kind = _pendingKind;
    unsigned width = 0, height = 0;
    NSData *pixels = nil;
    if (kind == RECORD_KIND_PICTURE) {
        pixels = [_pendingPixels copy];
        width = _pendingWidth;
        height = _pendingHeight;
    }
    else if (!_wrotePicture && _seed) {
        // D21: the first record always holds a picture: the last one the core drew
        kind = RECORD_KIND_PICTURE;
        pixels = _seed;
        width = _seedWidth;
        height = _seedHeight;
    }
    if (kind == RECORD_KIND_PICTURE) {
        _wrotePicture = true;
    }
    uint8_t flags = _pendingFlags;

    if (atomic_fetch_add(&_backlog, 1) >= MAX_BACKLOG) {
        pthread_mutex_unlock(&_mutex);
        dispatch_async(_queue, ^{
            [self failWithReason:@"write too slow"];
        });
        return;
    }
    dispatch_async(_queue, ^{
        [self writeRecord:number kind:kind flags:flags width:width height:height pixels:pixels audio:audio];
        atomic_fetch_sub(&_backlog, 1);
    });
    pthread_mutex_unlock(&_mutex);
}

#pragma mark - Writer queue

- (void)writeRecord:(uint64_t)number kind:(uint8_t)kind flags:(uint8_t)flags
              width:(unsigned)width height:(unsigned)height pixels:(NSData *)pixels audio:(NSData *)audio
{
    if (!_file) return; // Stopped or failed while this record was queued

    // D27: this frame's samples go in first, so the record carries the count including them
    if (audio.length && _wavFile && _samplesWritten * 4 + audio.length > MAX_WAV_DATA_BYTES) {
        [self failWithReason:@"audio limit"];
        return;
    }
    if (audio.length && _wavFile) {
        if (fwrite(audio.bytes, audio.length, 1, _wavFile) != 1) {
            [self failWithReason:[NSString stringWithFormat:@"write %s", strerror(errno)]];
            return;
        }
        _samplesWritten += audio.length / 4;
    }

    uint8_t *compressed = NULL;
    uLongf compressedLength = 0;
    if (pixels) {
        // D23: RGB888, rows top to bottom. Cocoa's pixels are R, G, B, A in memory.
        size_t count = width * height;
        uint8_t *rgb = malloc(count * 3);
        compressedLength = compressBound(count * 3);
        compressed = malloc(compressedLength);
        if (!rgb || !compressed) {
            free(rgb);
            free(compressed);
            [self failWithReason:@"write out of memory"];
            return;
        }
        const uint8_t *rgba = pixels.bytes;
        for (size_t i = 0; i < count; i++) {
            rgb[i * 3] = rgba[i * 4];
            rgb[i * 3 + 1] = rgba[i * 4 + 1];
            rgb[i * 3 + 2] = rgba[i * 4 + 2];
        }
        int result = compress2(compressed, &compressedLength, rgb, count * 3, COMPRESSION_LEVEL);
        free(rgb);
        if (result != Z_OK) {
            free(compressed);
            [self failWithReason:@"write compression failed"];
            return;
        }
    }

    uint8_t head[28] = {0,};
    put64(head, number);
    put64(head + 8, _samplesWritten); // Audio samples written so far; 0 without audio (D27)
    head[16] = kind;
    head[17] = flags;
    put16(head + 18, width);
    put16(head + 20, height);
    put32(head + 24, (uint32_t)compressedLength);
    bool ok = fwrite(head, sizeof(head), 1, _file) == 1 &&
              (!compressedLength || fwrite(compressed, compressedLength, 1, _file) == 1);
    int error = errno;
    free(compressed);
    if (!ok) {
        [self failWithReason:[NSString stringWithFormat:@"write %s", strerror(error)]];
        return;
    }
    _records++;
}

@end
