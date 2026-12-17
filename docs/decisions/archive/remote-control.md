# SameBoy decisions archive: the remote-control port

Built decisions about the Cocoa app's remote-control port and the builds other
projects run it from. The open and recent ones are in
[`../../DECISIONS.md`](../../DECISIONS.md).

### D-9: Fix the remote-control port's memory growth, and when to rebuild RoS-Map's app?
- **Status:** built (#29, `develop` at `c92167d`; RoS-Map's app rebuilt from it 2026-12-17, and GB-AI-Player told through `../handoffs/GB-AI-Player/`)
- **Recommendation:** Yes, fix it in a `next` PR. GB-AI-Player measured the app at 2.2 GB after about 18 hours of a client sending a batch every frame. In `Cocoa/GBRemoteControl.m`, neither the emulation thread's `frameBoundary:`/`waitIfPaused:` nor the socket thread's loop drains an autorelease pool. So every command's autoreleased words, replies and encoded data stay alive until the window closes. Add an `@autoreleasepool` around the work in those three places only: not in `Document.m`'s run loop, which turns millions of times a second. Verify before and after with a test instance on port 8766. Rebuild `build/ros-map/bin/SameBoy.app` (D-8) only when the operator says, because GB-AI-Player's session runs from it.
- **Resolution:** Yes to the fix and to test windows; rebuild now, as GB-AI-Player is on hold (operator, 2026-12-17). GB-AI-Player keeps the emulator closed until SameBoy names the fixed build.
- **Measured** (test instance on `joyprobe.gb`, port 8766, after a 20 s warm-up; then 2 minutes of GB-AI-Player's batch `KEYS 00`, `FRAME`, `READ_DIRECT oam 0 160`, `READ FF40 1`, `FRAME`, `WAIT 1`; `heap --diffFrom` a memory graph taken at the start):
  - before the fix (`develop` `f7b7744`): 3,102 batches left 18,613 `NSConcreteMutableData`, 12,410 `NSMutableArray`, about 37,000 strings and 123 autorelease-pool pages, about 7.9 MB in all. The footprint went from 58 MB to 73 MB.
  - after it: 3,309 batches left none of those (10 strings). The footprint went from 72 MB to 67 MB. About 2.2 MB of untyped buffers appears in both runs, unrelated to the port.
  - the four checks in `Misc/remote_control/` pass on the fixed build: frames, reads and keys; pause and step; watch mode (17/17); recording (26/26).
- **Not the port:** the 40% CPU. Without a client, the port only wakes every 100 ms, and Developer Mode only changes menus and the console. GB-AI-Player doesn't need an upstream comparison now.
- **Source:** GB-AI-Player's notes, `../handoffs/SameBoy/done/2026-12-17-from-GB-AI-Player-memory-and-cpu.md` and `…-memory-reply.md`, 2026-12-17
