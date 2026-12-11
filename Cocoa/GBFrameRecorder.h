#import <Foundation/Foundation.h>
#import <Core/gb.h>

/* Records the LCD output, one numbered record per counted frame, to a .sbrec file.
   See docs/tads/frame-recording.md for the decisions and the file format. One
   recorder belongs to each document and is reused across recordings (D20). */

@interface GBFrameRecorder : NSObject
/* True while a recording runs. Readable from any thread. */
@property (readonly) bool recording;
/* The current or last recording's file, first frame number and record count. */
@property (readonly) NSString *path;
@property (readonly) uint64_t firstFrame;
@property (readonly) uint64_t records;
/* Why the last recording stopped by itself (a write error), or nil. */
@property (readonly) NSString *stopReason;
/* Called on an arbitrary thread whenever a recording starts or stops, error stops
   included. */
@property (copy) void (^stateChanged)(void);

/* Must be called on the emulation thread or while emulation isn't running, i.e. via
   -[Document performAtomicBlock:]. `firstFrame` is the number the first record will
   carry; `numberedByPort` says whether later numbers come from the port's counter
   (D22). `seed` is the last picture the core drew, stored if the first counted frame
   draws none (D21). With an `audioPath`, also writes a WAV of the samples passed to
   -audioSample: at `sampleRate` (D27). Never overwrites a file unless `overwrite` is
   set (D26). Returns nil on success, or an error message. */
- (NSString *)startWithPath:(NSString *)path
                  audioPath:(NSString *)audioPath
                 sampleRate:(unsigned)sampleRate
                  overwrite:(bool)overwrite
                 firstFrame:(uint64_t)firstFrame
             numberedByPort:(bool)numberedByPort
                       seed:(const uint32_t *)seed
                      width:(unsigned)width
                     height:(unsigned)height;
/* Stops the recording and waits for every queued record to be written. Any thread.
   Returns the number of records written. If finishing the files failed, stopReason
   says why. */
- (uint64_t)stop;

/* Emulation thread only. */
/* From the vblank callback, before the view flips its buffers, for every vblank type. */
- (void)vblank:(GB_vblank_type_t)type pixels:(const uint32_t *)pixels width:(unsigned)width height:(unsigned)height;
/* At the frame boundary after a vblank, in the single-core run loop (D21). `portFrame`
   is the port's FRAME count after this frame, used when numbered by the port.
   `sampleRate` is the core's current one; a change stops an audio recording (D27). */
- (void)frameEnded:(uint64_t)portFrame sampleRate:(unsigned)sampleRate;
/* From the core's sample callback, for every sample, before volume and playback (D27). */
- (void)audioSample:(const GB_sample_t *)sample;
/* When the single-core run loop starts: drops a vblank seen outside it (linked play). */
- (void)loopStarted;
/* When the single-core run loop exits: audio isn't buffered again until it restarts. */
- (void)loopStopped;
@end
