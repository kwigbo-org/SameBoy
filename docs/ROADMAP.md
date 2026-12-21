# SameBoy: roadmap

The work ahead, in the shape "Roadmap" in `../Agent-Manager/CODE_REVIEW_PROCESS.md` sets. Decisions are in [`DECISIONS.md`](DECISIONS.md). The old root `ROADMAP.md`, the 2026 SDK tester plan, is kept as history in [`archive/sdk-tester-plan.md`](archive/sdk-tester-plan.md); none of its unbuilt items is planned.

## Goal

SameBoy is a fork that serves the other projects. It is done when what they rely on works at `develop`, and stays working: GB-SDK's tester (`sameboy_tester` and its flags), the Cocoa app with its remote-control port for RoS-Map and GB-AI-Player, and the `SameBoyCore` SPM package for GB-Suite, on macOS and iOS. `master` stays a clean mirror of upstream, so the fork can take upstream's fixes and offer its own back. It is checked by `scripts/check.sh`, run through Manager's `run-tests.sh` before every merge. New work comes as requests from those projects, through `../handoffs/SameBoy/`.

## Now

None.

## Next

None.

## Later

### R-2: Offer the three upstream fixes to LIJI32/SameBoy
- **Status:** on hold
- **Kind:** fix
- **Why:** fixes found in the fork belong upstream too, and an upstream sync then keeps them for free.
- **Links:** review-only PRs #13, #15 and #17
- **Source:** D-4 (operator, 2026-12-13: on hold until further notice)

---

## Archive

- [Process](roadmap/archive/process.md): R-1.
