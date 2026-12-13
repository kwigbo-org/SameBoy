# SameBoy decisions archive: fork housekeeping

Built decisions about how the fork is run. The open and recent ones are in
[`../../DECISIONS.md`](../../DECISIONS.md).

### D-0: Upstream fixes go through review-only PRs that stay open as "DO NOT MERGE"
- **Status:** built
- **Resolution:** Confirmed (operator, 2026-12-01). A fix with an upstream story is cut from `master` and opened against our `master` as "[DO NOT MERGE — upstream review] …" so the operator can review the change set. It's never merged here. On the operator's go it's opened to `LIJI32/SameBoy` from the same branch, and the internal PR is closed. #13, #15 and #17 are in that state, on hold (D-4).
- **Source:** open PRs, 2026-12-13

### D-3: What happens to the branch `saved/frame-recording-checks`?
- **Status:** built
- **Recommendation:** Delete it: `develop` held all of it (`c0da50b`) plus the Step 3 log entry.
- **Resolution:** Delete, and clean up branches that aren't needed (operator, 2026-12-13). Done the same day. It was a local branch only. The branches left on GitHub are all needed: `master`, `develop`, `next`, and the three `feature/*` branches behind the on-hold upstream PRs (D-4).
- **Source:** portable-layout Step 2, 2026-12-13
