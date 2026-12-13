# SameBoy: decisions

Read this first. Protocol: "Decisions" in
[`../../Agent-Manager/CODE_REVIEW_PROCESS.md`](../../Agent-Manager/CODE_REVIEW_PROCESS.md)
(from this file; `../Agent-Manager/…` from the repo root).

## Open

### D-2: How does Phase 3 (the SDK harness over libsameboy) work now the harness is Swift?
- **Status:** open, waiting on GB-SDK's onboarding
- **Recommendation:** Drop the Python `ctypes` plan in ROADMAP.md, which was written before the harness moved to Swift. If the SDK ever needs the core in-process, it should link the `SameBoyCore` SPM package from its Swift harness. Until then, it keeps driving `sameboy_tester` as it does now. Not `libsameboy.dylib`, which doesn't export its API on macOS (D-7). Settle it with GB-SDK when it's onboarded. Refresh LIBSAMEBOY.md only if this goes the libsameboy way.
- **Resolution:** —
- **Source:** ROADMAP.md, 2026-12-02

## Resolved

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

None waiting: D-0, D-1, D-3 and D-6 are in [`decisions/archive/fork-housekeeping.md`](decisions/archive/fork-housekeeping.md).
