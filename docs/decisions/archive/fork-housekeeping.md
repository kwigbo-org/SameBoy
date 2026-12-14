# SameBoy decisions archive: fork housekeeping

Built decisions about how the fork is run. The open and recent ones are in
[`../../DECISIONS.md`](../../DECISIONS.md).

### D-0: Upstream fixes go through review-only PRs that stay open as "DO NOT MERGE"
- **Status:** built
- **Resolution:** Confirmed (operator, 2026-12-01). A fix with an upstream story is cut from `master` and opened against our `master` as "[DO NOT MERGE — upstream review] …" so the operator can review the change set. It's never merged here. On the operator's go it's opened to `LIJI32/SameBoy` from the same branch, and the internal PR is closed. #13, #15 and #17 are in that state, on hold (D-4).
- **Source:** open PRs, 2026-12-13

### D-1: What happens to the Linux-only build targets now the Linux box is gone?
- **Status:** built
- **Recommendation:** Leave `make sdl`, `make libretro` and `make lib` in the tree, unsupported. No project uses them. They're upstream's, so removing them would make every sync conflict. All three built on the Mac on 2026-12-13 at `develop` `6f5e957`.
- **Resolution:** Agreed (operator, 2026-12-13). No checks for them, and no fixes unless a project needs one. CLAUDE.md's "Build host" table says so.
- **Source:** portable-layout move, 2026-12-13

### D-2: How does Phase 3 (the SDK harness over libsameboy) work now the harness is Swift?
- **Status:** built (#27, `develop` at `b6db752`)
- **Recommendation:** Drop the Python `ctypes` plan in ROADMAP.md, which was written before the harness moved to Swift. If the SDK ever needs the core in-process, it should link the `SameBoyCore` SPM package from its Swift harness. Until then, it keeps driving `sameboy_tester` as it does now. Not `libsameboy.dylib`, which doesn't export its API on macOS (D-7). Settle it with GB-SDK when it's onboarded. Refresh LIBSAMEBOY.md only if this goes the libsameboy way.
- **Resolution:** Agreed, as recommended (operator, 2026-12-14).
- **Built:** ROADMAP.md's Phase 3 now names the SPM route, and LIBSAMEBOY.md's banner says the `ctypes` plan is dropped and its refresh waits on a `libsameboy` consumer. Found while doing it: the SPM package is built with `GB_DISABLE_DEBUGGER`, so `GB_debugger_*` isn't available in-process; the four calls Phase 3 lists (registers, direct access, pixels, execution callback) are. GB-SDK is told through `../handoffs/GB-SDK/`, for its onboarding.
- **Source:** ROADMAP.md, 2026-12-02

### D-3: What happens to the branch `saved/frame-recording-checks`?
- **Status:** built
- **Recommendation:** Delete it: `develop` held all of it (`c0da50b`) plus the Step 3 log entry.
- **Resolution:** Delete, and clean up branches that aren't needed (operator, 2026-12-13). Done the same day. It was a local branch only. The branches left on GitHub are all needed: `master`, `develop`, `next`, and the three `feature/*` branches behind the on-hold upstream PRs (D-4).
- **Source:** portable-layout Step 2, 2026-12-13

### D-6: Should an already-open document take the remote-control port when it frees up?
- **Status:** built
- **Recommendation:** Leave it as built: per the remote-control TAD's D9, only a newly opened document claims a free port. Taking it over from an open window would make the holder unpredictable when several are open.
- **Resolution:** Leave it (operator, 2026-12-13).
- **Source:** RoS-Map's watch-mode Step 2 note, 2026-12-03
