#import <Foundation/Foundation.h>

/* A local, opt-in remote-control port: read memory, hold buttons, count frames,
   pause and step. Off unless the GBRemoteControlPort user default is set.
   See docs/tads/remote-control.md for the protocol. */

@interface GBRemoteControl : NSObject
/* Returns nil if the port is disabled, already held by another document, or
   can't be bound. */
+ (instancetype)remoteControlIfEnabled;
/* Disconnects the client and frees the port. Safe to call more than once. */
- (void)close;
@property (readonly) bool clientConnected;
@end
