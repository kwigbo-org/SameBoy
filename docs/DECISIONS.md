# SameBoy: decisions

Read this first. Protocol: "Decisions" in
[`../../Agent-Manager/CODE_REVIEW_PROCESS.md`](../../Agent-Manager/CODE_REVIEW_PROCESS.md)
(from this file; `../Agent-Manager/…` from the repo root).

## Open

### D-1: What happens to the Linux-only build targets now the Linux box is gone?
- **Status:** open
- **Recommendation:** Leave them in the tree, but don't treat them as ours to keep working.
  - **No project needs them today.**
    - `make sdl` is a second desktop frontend; the operator and RoS-Map use the Cocoa app.
    - `make libretro` is a core for RetroArch, which nothing here uses.
    - `make lib` (libsameboy) was meant for the SDK's Phase 3, which now points at the SPM package instead (D-2).
    - The SDK uses `make tester`, and GB-Editor-iOS uses the SPM package.
  - **They're upstream's.** They arrive with every sync, and removing them would make each sync conflict.
  - **They build on the Mac.** On 2026-12-13, at `develop` `6f5e957`, all three built:
    - the SDL frontend links Homebrew's `sdl2-compat`;
    - the libretro core exports its 26 `retro_*` entry points;
    - `libsameboy.a` exports the core API.

    The one defect is that `libsameboy.dylib` exports nothing on macOS (D-7).
  - So: no checks for them, no fixes unless a project needs one, and CLAUDE.md lists them as building on the Mac, not as supported.
- **Resolution:** —
- **Source:** portable-layout move, 2026-12-13

### D-2: How does Phase 3 (the SDK harness over libsameboy) work now the harness is Swift?
- **Status:** open, waiting on GB-SDK's onboarding
- **Recommendation:** Drop the Python `ctypes` plan in ROADMAP.md, which was written before the harness moved to Swift. If the SDK ever needs the core in-process, it should link the `SameBoyCore` SPM package from its Swift harness. Until then, it keeps driving `sameboy_tester` as it does now. Not `libsameboy.dylib`, which doesn't export its API on macOS (D-7). Settle it with GB-SDK when it's onboarded. Refresh LIBSAMEBOY.md only if this goes the libsameboy way.
- **Resolution:** —
- **Source:** ROADMAP.md, 2026-12-02

### D-5: Cut a new `-spm` tag?
- **Status:** open
- **Recommendation:** Not yet. GB-Editor-iOS pins `v0.1.1-spm` (core 1.0.3), while `develop` is core 1.0.5. A new tag only helps once that project wants 1.0.5, and it's paused. When it asks, tag from `develop` after an iOS-destination build.
- **Resolution:** —
- **Source:** upstream sync to 1.0.5, 2026-12-01

### D-6: Should an already-open document take the remote-control port when it frees up?
- **Status:** open
- **Recommendation:** Leave it as built. Per the remote-control TAD's D9, only a newly opened document claims a free port. RoS-Map met it once, when restored windows took the port, and worked around it by closing them. Revisit only if it comes up again.
- **Resolution:** —
- **Source:** RoS-Map's watch-mode Step 2 note, 2026-12-03

### D-7: Fix `libsameboy.dylib` exporting nothing on macOS?
- **Status:** open
- **Recommendation:** Not now. On Darwin, `Makefile:388` adds `-Wl,-exported_symbols_list,` with an empty list to every link. That's right for the apps, but it leaves the shared library with no API. It's upstream's Makefile. No consumer uses the dylib (D-2 points to SPM), so fix it only when one does, on a branch from `master`, and offer it upstream like D-4.
- **Resolution:** —
- **Source:** D-1 build check, 2026-12-13

## Resolved

### D-4: Submit the three upstream fixes to LIJI32/SameBoy?
- **Status:** resolved
- **Recommendation:** Review each review-only PR and say go for each; on go, open it to `LIJI32/SameBoy:master` from the same branch and close the internal PR.
- **Resolution:** On hold till further notice (operator, 2026-12-13). #13, #15 and #17 stay open as review-only PRs, and their `feature/*` branches stay. Nothing is submitted upstream until the operator says so.
- **Source:** PRs #13, #15, #17

## Resolved and built

None waiting: D-0 and D-3 are in [`decisions/archive/fork-housekeeping.md`](decisions/archive/fork-housekeeping.md).
