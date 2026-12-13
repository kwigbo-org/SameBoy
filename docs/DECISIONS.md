# SameBoy: decisions

Read this first. Protocol: "Decisions" in
[`../../Agent-Manager/CODE_REVIEW_PROCESS.md`](../../Agent-Manager/CODE_REVIEW_PROCESS.md)
(from this file; `../Agent-Manager/…` from the repo root).

## Open

### D-1: What happens to the Linux-only build targets now the Linux box is gone?
- **Status:** open
- **Recommendation:** Keep all three as Mac targets. On 2026-12-13, `make sdl`, `make libretro` and `make lib` all built on the Mac (`develop` at `6f5e957`):
  - the SDL frontend links Homebrew's `sdl2-compat`;
  - the libretro core exports its 26 `retro_*` entry points;
  - `libsameboy.a` exports the core API.

  The one defect is that `libsameboy.dylib` exports nothing on macOS (D-7). CLAUDE.md now lists the three as Mac targets.
- **Resolution:** —
- **Source:** portable-layout move, 2026-12-13

### D-2: How does Phase 3 (the SDK harness over libsameboy) work now the harness is Swift?
- **Status:** open, waiting on GB-SDK's onboarding
- **Recommendation:** Drop the Python `ctypes` plan in ROADMAP.md, which was written before the harness moved to Swift. If the SDK ever needs the core in-process, it should link the `SameBoyCore` SPM package from its Swift harness. Until then, it keeps driving `sameboy_tester` as it does now. Not `libsameboy.dylib`, which doesn't export its API on macOS (D-7). Settle it with GB-SDK when it's onboarded. Refresh LIBSAMEBOY.md only if this goes the libsameboy way.
- **Resolution:** —
- **Source:** ROADMAP.md, 2026-12-02

### D-3: What happens to the branch `saved/frame-recording-checks`?
- **Status:** open
- **Recommendation:** Delete it. It points at `c0da50b`, a commit from #22's branch. `develop` holds all of it plus the Step 3 log entry: `git diff c0da50b develop` changes only `docs/tads/frame-recording.md`, adding 12 lines. So nothing would be lost.
- **Resolution:** —
- **Source:** portable-layout Step 2, 2026-12-13

### D-4: Submit the three upstream fixes to LIJI32/SameBoy?
- **Status:** open since 2026-12-01 (#13 since 2026-10-25)
- **Recommendation:** Review each review-only PR and say go for each. On go, I open it to `LIJI32/SameBoy:master` from the same branch and close the internal PR (D-0).
  - **#13:** DMG length timers survive NR52 power-off. Real-DMG evidence; on no branch of ours.
  - **#15:** Cocoa registers defaults before launch documents open. Already on `develop` via #16.
  - **#17:** turning bounce emulation off cancels pending bounces. A headless harness showed 10/20 before and 20/20 after. It closes the remote-control TAD's D7 known limit.
- **Resolution:** —
- **Source:** PRs #13, #15, #17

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

## Resolved and built

### D-0: Upstream fixes go through review-only PRs that stay open as "DO NOT MERGE"
- **Status:** built
- **Resolution:** Confirmed (operator, 2026-12-01). A fix with an upstream story is cut from `master` and opened against our `master` as "[DO NOT MERGE — upstream review] …" so the operator can review the change set. It's never merged here. On the operator's go it's opened to `LIJI32/SameBoy` from the same branch, and the internal PR is closed. #13, #15 and #17 are in that state (D-4).
- **Source:** open PRs, 2026-12-13
