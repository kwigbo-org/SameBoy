# SameBoy: decisions

Read this first. Protocol: "Decisions" in
[`../../Agent-Manager/CODE_REVIEW_PROCESS.md`](../../Agent-Manager/CODE_REVIEW_PROCESS.md)
(from this file; `../Agent-Manager/…` from the repo root).

## Open

None.

## Resolved: standing principles

### D-8: Who builds `SameBoy.app` for RoS-Map's play sessions, from which branch, and where?
- **Status:** resolved; a standing arrangement
- **Recommendation:** SameBoy builds it, from `develop`, into a folder of its own, and RoS-Map only opens it. Why `develop` and not `next` (RoS-Map asked for `next`): `next` carries work not yet reviewed, and the port, watch mode and recording (#14, #21, #22) are all on `develop`. Why a folder of its own: SameBoy's own `make cocoa` runs write `build/bin/SameBoy.app`, and they mustn't change the app RoS-Map is playing with. The alternative, RoS-Map building into its own `build/`, would build whatever is in this working tree, unreviewed edits included.
- **Resolution:** Yes, as recommended (operator, 2026-12-13). For RoS-Map:
  - **Who builds:** SameBoy, in this checkout, with `make cocoa BIN=build/ros-map/bin OBJ=build/ros-map/obj`. RoS-Map never builds in or writes to `../SameBoy`.
  - **Branch:** `develop`. Rebuilt after each merge to `develop` that touches the port, watch mode or recording, and after any `make clean` (which deletes all of `build/`).
  - **Path:** `../SameBoy/build/ros-map/bin/SameBoy.app`, from RoS-Map's root.
  - **Current build:** `develop` at `c92167d`, 2026-12-17, with D-9's memory fix; ad-hoc signed. GB-AI-Player runs it too. (First built at `a8b6719`, 2026-12-13, with no errors or warnings.) The app's code is in `Contents/Library/QuickLook/SameBoy.qlgenerator/Contents/MacOS/SameBoy.dylib`, which the small `Contents/MacOS/SameBoy` re-exports (upstream's layout), and the `GBRemoteControlPort` default is in it. The same code, built into the scratchpad, passed the four `Misc/remote_control/` checks (D-9).
- **Source:** RoS-Map's request (its D-4), relayed 2026-12-13

### D-11: Once tests gate SameBoy's merges, how does a `feature/` branch cut from `master` reach `develop`?
- **Status:** resolved; a standing rule, in CLAUDE.md's "Internal PRs" lines
- **Recommendation:** Through `next`, never straight from `feature/` to `develop`. Once SameBoy joins the test record (Manager's tests plan, Step 4), `run-tests.sh` runs only a command committed in `docs/tests.json`. A branch cut from `master`, which upstream fixes are, has neither that file nor `scripts/check.sh`, so it can never pass the gate. The upstream PR stays on the `feature/` branch, against `LIJI32/SameBoy`, as D-0 has it. SameBoy's own copy of the fix is cherry-picked onto `next` and goes through the usual `next` → `develop` PR. CLAUDE.md's "Internal PRs" line changes to say so. None is open today: #13, #15 and #17 target `master` and are on hold (D-4).
- **Resolution:** Yes, through `next` (operator, 2026-12-20). And a standing rule with it: **any fix the `next` PR's review or SameBoy's own use finds in an upstream change goes back onto its `feature/` branch too,** so the upstream PR always carries it. The operator: "We always want upstream fixes to be fixed if we find issues in our own usage."
- **Source:** SameBoy's review of Manager's tests plan, 2026-12-17; the switch, 2026-12-20

## Resolved

### D-4: Submit the three upstream fixes to LIJI32/SameBoy?
- **Status:** resolved
- **Recommendation:** Review each review-only PR and say go for each. On go, open it to `LIJI32/SameBoy:master` from the same branch and close the internal PR.
- **Resolution:** On hold till further notice (operator, 2026-12-13). #13, #15 and #17 stay open as review-only PRs, and their `feature/*` branches stay. Nothing is submitted upstream until the operator says so.
- **Source:** PRs #13, #15, #17

### D-5: Cut a new `-spm` tag?
- **Status:** resolved
- **Recommendation:** Not yet. GB-Editor-iOS pins `v0.1.1-spm` (core 1.0.3), while `develop` is core 1.0.5. A new tag only helps once that project wants 1.0.5, and it's paused. When it asks, tag from `develop` after an iOS-destination build.
- **Resolution:** No tag now: GB-Editor-iOS doesn't need to update at this time (operator, 2026-12-13). Revisit when it asks for core 1.0.5. (GB-Editor-iOS has since been renamed GB-Suite, Manager's D-32.)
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
- [The tester](decisions/archive/tester.md): D-10.
