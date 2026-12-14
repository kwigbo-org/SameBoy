# SameBoy: decisions

Read this first. Protocol: "Decisions" in
[`../../Agent-Manager/CODE_REVIEW_PROCESS.md`](../../Agent-Manager/CODE_REVIEW_PROCESS.md)
(from this file; `../Agent-Manager/…` from the repo root).

## Open

None.

## Resolved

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

### D-2: How does Phase 3 (the SDK harness over libsameboy) work now the harness is Swift?
- **Status:** built (docs); archive on the next pass
- **Recommendation:** Drop the Python `ctypes` plan in ROADMAP.md, which was written before the harness moved to Swift. If the SDK ever needs the core in-process, it should link the `SameBoyCore` SPM package from its Swift harness. Until then, it keeps driving `sameboy_tester` as it does now. Not `libsameboy.dylib`, which doesn't export its API on macOS (D-7). Settle it with GB-SDK when it's onboarded. Refresh LIBSAMEBOY.md only if this goes the libsameboy way.
- **Resolution:** Agreed, as recommended (operator, 2026-12-14).
- **Built:** ROADMAP.md's Phase 3 now names the SPM route, and LIBSAMEBOY.md's banner says the `ctypes` plan is dropped and its refresh waits on a `libsameboy` consumer. Found while doing it: the SPM package is built with `GB_DISABLE_DEBUGGER`, so `GB_debugger_*` isn't available in-process; the four calls Phase 3 lists (registers, direct access, pixels, execution callback) are. GB-SDK is told through `../handoffs/GB-SDK/`, for its onboarding.
- **Source:** ROADMAP.md, 2026-12-02

---

## Archive

- [Fork housekeeping](decisions/archive/fork-housekeeping.md): D-0, D-1, D-3, D-6.
