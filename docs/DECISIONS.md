# SameBoy: decisions

Read this first. Protocol: "Decisions" in
[`../../Agent-Manager/CODE_REVIEW_PROCESS.md`](../../Agent-Manager/CODE_REVIEW_PROCESS.md)
(from this file; `../Agent-Manager/…` from the repo root).

## Open

None.

## Resolved

### D-10: Build GB-SDK's two tester features (per-frame pictures, a `poke` script verb)?
- **Status:** resolved; being built (TAD first)
- **Recommendation:** Yes, both, through a TAD at `docs/tads/tester-frame-screenshots.md` with GB-SDK as consumer, then the code as its steps in the same PR. They are a new interface another project builds on, so they need a TAD (`Tester/TAD.md` is the shipped profiling TAD, so it's frozen). The TAD's main choice: the tester's "frame" is a 139,810-tick slice, not a video frame (`Tester/main.c:1198`, 140,448 ticks a real frame). So pictures numbered by the tester's counter, as GB-SDK asks, would skip a picture about once every 220 frames, which looks like the flicker GB-SDK is testing for. My proposal: number the pictures by real video frame, and add that number to the trace beside the tester's frame, so a test can line them up. The rest is simple: rendering on through the requested range (today it's on only for the last frame), a white picture marked in the trace for an LCD-off frame, and `poke ADDR VALUE` applied where `press` is. GB-SDK's other Step 1 work isn't waiting on this.
- **GB-SDK agrees** (2026-12-19) to numbering by video frame, and asks that a script event's trace row show the video frame it applied in. The new trace column covers that: the trace writes a row per tester frame, and script events apply at that frame's end. GB-SDK doesn't need a tag, and will review the TAD as consumer.
- **Resolution:** Yes, both, as recommended (operator, 2026-12-19).
- **Source:** GB-SDK's notes, `../handoffs/SameBoy/2026-12-19-from-GB-SDK-per-frame-screenshots.md` (its D-6) and `../handoffs/SameBoy/done/2026-12-19-from-GB-SDK-video-frame-numbering-yes.md`, 2026-12-19

### D-8: Who builds `SameBoy.app` for RoS-Map's play sessions, from which branch, and where?
- **Status:** resolved; a standing arrangement
- **Recommendation:** SameBoy builds it, from `develop`, into a folder of its own, and RoS-Map only opens it. Why `develop` and not `next` (RoS-Map asked for `next`): `next` carries work not yet reviewed, and the port, watch mode and recording (#14, #21, #22) are all on `develop`. Why a folder of its own: SameBoy's own `make cocoa` runs write `build/bin/SameBoy.app`, and they mustn't change the app RoS-Map is playing with. The alternative, RoS-Map building into its own `build/`, would build whatever is in this working tree, unreviewed edits included.
- **Resolution:** Yes, as recommended (operator, 2026-12-13). For RoS-Map:
  - **Who builds:** SameBoy, in this checkout, with `make cocoa BIN=build/ros-map/bin OBJ=build/ros-map/obj`. RoS-Map never builds in or writes to `../SameBoy`.
  - **Branch:** `develop`. Rebuilt after each merge to `develop` that touches the port, watch mode or recording, and after any `make clean` (which deletes all of `build/`).
  - **Path:** `../SameBoy/build/ros-map/bin/SameBoy.app`, from RoS-Map's root.
  - **Current build:** `develop` at `c92167d`, 2026-12-17, with D-9's memory fix; ad-hoc signed. GB-AI-Player runs it too. (First built at `a8b6719`, 2026-12-13, with no errors or warnings.) The app's code is in `Contents/Library/QuickLook/SameBoy.qlgenerator/Contents/MacOS/SameBoy.dylib`, which the small `Contents/MacOS/SameBoy` re-exports (upstream's layout), and the `GBRemoteControlPort` default is in it. The same code, built into the scratchpad, passed the four `Misc/remote_control/` checks (D-9).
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
- [The remote-control port](decisions/archive/remote-control.md): D-9.
