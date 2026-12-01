#import <Foundation/Foundation.h>
#import <Core/gb.h>

/* A local, opt-in remote-control port: read memory, hold buttons, count frames,
   pause and step. Off unless the GBRemoteControlPort user default is set.
   See docs/tads/remote-control.md for the protocol. */

@interface GBRemoteControl : NSObject
/* Returns nil if the port is disabled, already held by another document, or
   can't be bound. */
+ (instancetype)remoteControlIfEnabled;
/* Disconnects the client and frees the port. Safe to call more than once. */
- (void)close;
/* True while a client is connected; the remote mask then owns the keypad (D7). */
@property (readonly) bool clientConnected;
/* Called on the socket thread whenever a client connects or disconnects. */
@property (copy) void (^connectionChanged)(void);

/* Emulation thread only, from the single-core branch of -[Document run] (D5). */
- (void)runLoopStarted:(GB_gameboy_t *)gb;
- (void)frameBoundary:(GB_gameboy_t *)gb;
- (void)runLoopStopped;
/* Call before each GB_run. While remote-paused with no frames left to step, waits up
   to 10ms for a command, drains the queue, and returns true; the caller then services
   its atomic block and re-checks _running instead of running (D8). Lock-free otherwise. */
- (bool)waitIfPaused:(GB_gameboy_t *)gb;
/* Emulation thread only, from the vblank callback, for every vblank type (D5). */
- (void)vblank;
@end
