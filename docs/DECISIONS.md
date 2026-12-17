# SameBoy: decisions

Read this first. Protocol: "Decisions" in
[`../../Agent-Manager/CODE_REVIEW_PROCESS.md`](../../Agent-Manager/CODE_REVIEW_PROCESS.md)
(from this file; `../Agent-Manager/…` from the repo root).

## Open

None.

## Resolved

### D-9: Fix the remote-control port's memory growth, and when to rebuild RoS-Map's app?
- **Status:** resolved; being built (fix PR, then the D-8 rebuild once it merges)
- **Recommendation:** Yes, fix it in a `next` PR. GB-AI-Player measured the app at 2.2 GB after about 18 hours of a client sending a batch every frame. In `Cocoa/GBRemoteControl.m`, neither the emulation thread's `frameBoundary:`/`waitIfPaused:` nor the socket thread's loop drains an autorelease pool. So every command's autoreleased words, replies and encoded data stay alive until the window closes. Add an `@autoreleasepool` around the work in those three places only: not in `Document.m`'s run loop, which turns millions of times a second. Verify before and after with a test instance on port 8766. Rebuild `build/ros-map/bin/SameBoy.app` (D-8) only when the operator says, because GB-AI-Player's session runs from it.
- **Resolution:** Yes to the fix and to test windows; rebuild now, as GB-AI-Player is on hold (operator, 2026-12-17). GB-AI-Player keeps the emulator closed until SameBoy names the fixed build.
- **Measured** (test instance on `joyprobe.gb`, port 8766, after a 20 s warm-up; then 2 minutes of GB-AI-Player's batch `KEYS 00`, `FRAME`, `READ_DIRECT oam 0 160`, `READ FF40 1`, `FRAME`, `WAIT 1`; `heap --diffFrom` a memory graph taken at the start):
  - before the fix (`develop` `f7b7744`): 3,102 batches left 18,613 `NSConcreteMutableData`, 12,410 `NSMutableArray`, about 37,000 strings and 123 autorelease-pool pages, about 7.9 MB in all. The footprint went from 58 MB to 73 MB.
  - after it: 3,309 batches left none of those (10 strings). The footprint went from 72 MB to 67 MB. About 2.2 MB of untyped buffers appears in both runs, unrelated to the port.
  - the four checks in `Misc/remote_control/` pass on the fixed build: frames, reads and keys; pause and step; watch mode (17/17); recording (26/26).
- **Not the port:** the 40% CPU. Without a client, the port only wakes every 100 ms, and Developer Mode only changes menus and the console. GB-AI-Player doesn't need an upstream comparison now.
- **Source:** GB-AI-Player's notes, `../handoffs/SameBoy/done/2026-12-17-from-GB-AI-Player-memory-and-cpu.md` and `…-memory-reply.md`, 2026-12-17

### D-8: Who builds `SameBoy.app` for RoS-Map's play sessions, from which branch, and where?
- **Status:** resolved; a standing arrangement
- **Recommendation:** SameBoy builds it, from `develop`, into a folder of its own, and RoS-Map only opens it. Why `develop` and not `next` (RoS-Map asked for `next`): `next` carries work not yet reviewed, and the port, watch mode and recording (#14, #21, #22) are all on `develop`. Why a folder of its own: SameBoy's own `make cocoa` runs write `build/bin/SameBoy.app`, and they mustn't change the app RoS-Map is playing with. The alternative, RoS-Map building into its own `build/`, would build whatever is in this working tree, unreviewed edits included.
- **Resolution:** Yes, as recommended (operator, 2026-12-13). For RoS-Map:
  - **Who builds:** SameBoy, in this checkout, with `make cocoa BIN=build/ros-map/bin OBJ=build/ros-map/obj`. RoS-Map never builds in or writes to `../SameBoy`.
  - **Branch:** `develop`. Rebuilt after each merge to `develop` that touches the port, watch mode or recording, and after any `make clean` (which deletes all of `build/`).
  - **Path:** `../SameBoy/build/ros-map/bin/SameBoy.app`, from RoS-Map's root.
  - **Current build:** `develop` at `a8b6719`, 2026-12-13; no errors or warnings, ad-hoc signed. The app's code is in `Contents/Library/QuickLook/SameBoy.qlgenerator/Contents/MacOS/SameBoy.dylib`, which the small `Contents/MacOS/SameBoy` re-exports (upstream's layout), and the `GBRemoteControlPort` default is in it. Not launched here: the port's first live check is RoS-Map's first session.
- **Source:** RoS-Map's request (its D-4), relayed 2026-12-13

### D-4: Submit the three upstream fixes to LIJI32/SameBoy?
- **Status:** resolved
- **Recommendation:** Review each review-only PR and say go for each. On go, open it to `LIJI32/SameBoy:master` from the same branch and close the internal PR.
- **Resolution:** On hold till further notice (operator, 2026-12-13). #13, #15 and #17 stay open as review-only PRs, and their `feature/*` branches stay. Nothing is submitted upstream until the operator says so.
- **Source:** PRs #13, #15, #17

### D-5: Cut a new `-spm` tag?
- **Status:** resolved
- **Recommendation:** Not yet. GB-Editor-iOS pins `v0.1.1-spm` (core 1.0.3), while `develop` is core 1.0.5. A new tag only helps once that project wants 1.0.5, and it's paused. When it asks, tag from `develop` after an iOS-destination build.
- **Resolution:** No tag now: GB-Editor-iOS doesn't need to update at this time (operator, 2026-12-13). Revisit when it asks for core 1.0.5.
- **Source:** upstream sync to 1.0.5, 2026-12-01

### D-7: Fix `libsameboy.dylib` exporting nothing on macOS?
- **Status:** resolved
- **Recommendation:** Not now. On Darwin, `Makefile:388` adds `-Wl,-exported_symbols_list,` with an empty list to every link. That's right for the apps, but it leaves the shared library with no API. It's upstream's Makefile. No consumer uses the dylib (D-2 points to SPM), so fix it only when one does, on a branch from `master`, and offer it upstream like D-4.
- **Resolution:** Leave it (operator, 2026-12-13). Revisit if a project needs the shared library.
- **Source:** D-1 build check, 2026-12-13

## Resolved and built

None.

---

## Archive

- [Fork housekeeping](decisions/archive/fork-housekeeping.md): D-0, D-1, D-2, D-3, D-6.
