# SameBoy: roadmap

The work ahead, in the shape "Roadmap" in `../Agent-Manager/CODE_REVIEW_PROCESS.md` sets. Decisions are in [`DECISIONS.md`](DECISIONS.md).

## Goal

SameBoy is a fork that serves the other projects. It is done when what they rely on works at `develop`, and stays working: GB-SDK's tester (`sameboy_tester` and its flags), the Cocoa app with its remote-control port for RoS-Map and GB-AI-Player, and the `SameBoyCore` SPM package for GB-Suite, on macOS and iOS. `master` stays a clean mirror of upstream, so the fork can take upstream's fixes and offer its own back. It is checked by `scripts/check.sh`, run through Manager's `run-tests.sh` before every merge. New work comes as requests from those projects, through `../handoffs/SameBoy/`.

## Now

### R-1: Join the shared test gate
- **Status:** in progress
- **Kind:** work
- **Why:** a merge can't land a change that breaks what another project builds on, untested.
- **Progress:** `scripts/check.sh` and `docs/tests.json` written; every stage passes (2.5 min cold, 9 s warm). Then Manager adds `kwigbo-org/SameBoy` to `TEST_RECORD_REPOS`.
- **Links:** `../Agent-Manager/docs/tads/project-tests.md` (Step 4)
- **Source:** Manager's D-59; SameBoy's review of it, 2026-12-17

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

- [The SDK tester plan](roadmap/archive/sdk-tester-plan.md): the root `ROADMAP.md` until 2026-12-21, with its phases; none of its unbuilt items is planned.
