#import <Foundation/Foundation.h>
#import <Core/gb.h>

/* A local, opt-in remote-control port: read memory, hold buttons, count frames,
   pause and step. Off unless the GBRemoteControlPort user default is set.
   See docs/tads/remote-control.md for the protocol, and docs/tads/remote-watch-mode.md
   for watch-only connections. */

@interface GBRemoteControl : NSObject
/* Returns nil if the port is disabled, already held by another document, or
   can't be bound. */
+ (instancetype)remoteControlIfEnabled;
/* Disconnects the client and frees the port. Safe to call more than once. */
- (void)close;
/* True while a controlling client (plain HELLO) is connected; the remote mask then
   owns the keypad (D7). False before a connection's HELLO and for a watcher. */
@property (readonly) bool clientControlling;
/* True while a watch-only client (HELLO watch) is connected; local input stays live. */
@property (readonly) bool clientWatching;
/* Answers RECORD [START <name> [audio] | STOP] (frame-recording D28) with its reply
   line. Called with the queue's owner (D10): the emulation thread at a frame boundary,
   or the socket thread while emulation isn't running. Nil means no RECORD command. */
@property (copy) NSString *(^recordCommand)(NSArray<NSString *> *arguments);
/* Called on the socket thread when a connection's HELLO sets its mode, and when a
   connection that had one disconnects. */
@property (copy) void (^connectionChanged)(void);

/* Emulation thread only, from the single-core branch of -[Document run] (D5). */
- (void)runLoopStarted:(GB_gameboy_t *)gb;
/* Frames counted so far, as FRAME reports them. Emulation thread only: that's the
   thread that counts them, in -frameBoundary:. */
@property (readonly) uint64_t frameCount;
- (void)frameBoundary:(GB_gameboy_t *)gb;
- (void)runLoopStopped;
/* Call before each GB_run. While remote-paused with no frames left to step, waits up
   to 10ms for a command, drains the queue, and returns true; the caller then services
   its atomic block and re-checks _running instead of running (D8). Lock-free otherwise. */
- (bool)waitIfPaused:(GB_gameboy_t *)gb;
/* Emulation thread only, from the vblank callback, for every vblank type (D5). */
- (void)vblank;
@end
