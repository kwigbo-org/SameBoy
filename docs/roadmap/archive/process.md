# SameBoy roadmap archive: process

Done and dropped items about how SameBoy is run. The work ahead is in [`../../ROADMAP.md`](../../ROADMAP.md).

### R-1: Join the shared test gate
- **Status:** done (2026-12-21)
- **Kind:** work
- **Why:** a merge can't land a change that breaks what another project builds on, untested.
- **Progress:** `scripts/check.sh` and `docs/tests.json` (#33). Manager's #190 (`e993119`) added `kwigbo-org/SameBoy` to `TEST_RECORD_REPOS`. A SameBoy merge now needs a pass recorded by `run-tests.sh` at `next`'s head, unless the operator overrides it with `merge-pr.sh --force`.
- **Links:** `../Agent-Manager/docs/tads/project-tests.md` (Step 4); #33
- **Source:** Manager's D-59; SameBoy's review of it, 2026-12-17
