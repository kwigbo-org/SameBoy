# SameBoy (kwigbo-org fork) — agent working notes

Anchor doc for any Claude Code session working in this repo. Read this
before assuming a workflow rule — including the rule that this file is not
itself canonical (see below).

**Start here:** read [`docs/DECISIONS.md`](docs/DECISIONS.md) first, ahead of
any conversation summary. It's the record of what the operator has decided
and what is waiting on them.

## Canonical process docs

The source of truth for the review and merge workflow, and for how projects
work together, lives in Manager's repo, `Agent-Manager`, beside this one in
`~/Documents/LLM-Projects/`:

| Doc | Covers |
|---|---|
| [`../Agent-Manager/CODE_REVIEW_PROCESS.md`](../Agent-Manager/CODE_REVIEW_PROCESS.md) | Layout, decisions, TAD phase, reviewer panel and tiers, majority-vote marker, iteration discipline, lane review, merge gates |
| [`../Agent-Manager/CLAUDE.md`](../Agent-Manager/CLAUDE.md) | What Manager owns, and the shared scripts and settings |

**Re-read the canon at the moment a rule is invoked.** Do not act on a cached
summary — panel composition, majority threshold, and merge gates have all
changed before. That warning applies to this file too: everything below is a
fork-local convenience, and the canon wins on any conflict.

### Manager's scripts and the hook

Call Manager's scripts where they live, from this repo's root:

```sh
../Agent-Manager/scripts/code-review.sh --pr <N>          # add --lite for routine PRs
MERGE_PR_BASE=develop MERGE_PR_HEAD=next ../Agent-Manager/scripts/merge-pr.sh <N>
../Agent-Manager/scripts/resolve-pr-comments.sh …
../Agent-Manager/scripts/lane-review.sh …
```

The shared settings' hook refuses any other form: a call after `cd`, a call
from a subfolder, or a copy of a script. It also refuses compound commands
(`&&`, `||`, `;`, pipes, background `&`, `bash -c`), so run one command per
call and use `git -C <path>` instead of `cd`. Projects can't write into
Manager's folder. Notes for Manager go through the operator.

`.claude/settings.json` is a link to the shared settings
(`../../Agent-Manager/settings/project.json`), and `.claude/settings.local.json`
holds this repo's own approvals. Both are in `.gitignore`.

### Decisions (summary; see "Decisions" in the canon)

- **`docs/DECISIONS.md`** holds each decision as a question, a
  recommendation and a resolution, grouped Open / Resolved / Resolved and
  built. Built entries move to `docs/decisions/archive/`.
- **Stop and surface:** when the operator's intent is unclear, or a choice
  changes direction, scope, a guardrail or another project's work, add an
  open entry with a recommendation, ask, and stop that thread.
- **The reply rule:** every message to the operator ends either with one
  line, "Nothing needed from you", or with a separate "Needs you" block,
  last: the question, the recommendation, and exactly what to reply.
- **The task list:** for work of more than one step, keep the session's
  task list current.

## Branch model (fork shape — differs from standard kwigbo repos)

| Branch | Role | Rule |
|---|---|---|
| `master` | Upstream mirror of `LIJI32/SameBoy` | Pull-and-push only for upstream sync. **Never merge into it** — it must stay fast-forwardable from upstream. |
| `develop` | Stable kwigbo branch (effective main) | Internal PRs target this. |
| `next` | Working branch | PRs go `next` → `develop`; reset from `develop` after each merge. |

Internal PRs: `next → develop`, or `feature/<name> → develop` when a change
has a plausible upstream story (cut those from `master`, not `develop`, so
kwigbo-only commits don't leak into an upstream PR).

Merge requires the fork-mode env vars — without them `merge-pr.sh` defaults to
`base=main head=develop` and refuses with a base/head mismatch:

```sh
MERGE_PR_BASE=develop MERGE_PR_HEAD=next ../Agent-Manager/scripts/merge-pr.sh <PR>
```

`gh pr create` on a fork defaults to **upstream** (`LIJI32/SameBoy`). Confirm
`git config remote.origin.gh-resolved` is `base` before diagnosing this as a
token problem.

## Build host

Everything builds and runs on the operator's Mac. Until 2026-10-04 a Linux
box built some targets; it was decommissioned then, and the frozen TADs'
mentions of it are history.

| Target | Notes |
|---|---|
| `make cocoa`, `make ios*`, QuickLook | The app, iOS and the QuickLook plugin. |
| `make tester`, `make bootroms` | RGBDS is installed. |
| `make sdl`, `make libretro`, `make lib` | Upstream's targets; no project uses them today. They built on the Mac on 2026-12-13 (`develop` at `6f5e957`), and SDL links Homebrew's `sdl2-compat`. `libsameboy.dylib` exports no symbols on macOS (`Makefile:388`), so use `libsameboy.a` or the SPM package. They stay in the tree, unsupported: no checks for them, and no fixes unless a project needs one (D-1). The dylib stays as it is until a project needs it (D-7). |
| `swift build` / `swift test`, `xcodebuild` | The SPM package; see below. Any change to `Package.swift` or `Core/include/` is accepted only against an iOS destination. |
| The SDK's harness (`../GB-SDK`) | `kwigbo-gb-sdk` moves to `../GB-SDK`; it's paused until then. Its Swift harness (`Tests/HarnessTests`, `KWIGBO_HARNESS=1`) runs **this checkout's** `build/bin/tester/sameboy_tester`, found through `SAMEBOY_FORK_DIR` or its own sibling path, which is the SDK's to update at its move. `make clean` here removes that binary; re-run `make tester`. |
| RoS-Map's play app | `make cocoa BIN=build/ros-map/bin OBJ=build/ros-map/obj` from `develop`; RoS-Map opens `build/ros-map/bin/SameBoy.app` (D-8). Rebuild after a merge that touches the port, watch mode or recording, and after any `make clean`. |
| Review panel and merge scripts | `../Agent-Manager/scripts/`, called from this repo's root. |

Corollary that has already cost one release: **a macOS-host `swift build`
does not prove iOS-buildability.** SwiftPM's resource auto-scan covers a
target's whole `path` regardless of any `sources:` filter, so a root-scoped
target picked up `Cocoa/*.xib` and broke iOS while macOS builds stayed green
(v0.1.0-spm → v0.1.1-spm). Package changes are accepted only against an
**iOS destination**. See [`SPM/TAD.md`](SPM/TAD.md) Decision 6 amendment.

Apple-side build invocations (the generated scheme is named for the *package*,
not the product — `-scheme SameBoyCore` fails):

```sh
swift build                                                        # macOS host
xcodebuild -scheme SameBoy -destination 'id=<simulator-UDID>' build  # UDID via: xcrun simctl list devices available
xcodebuild -scheme SameBoy -destination 'generic/platform=iOS' build
```

Address the simulator by `id=`, not by name: name-based destinations
(`platform=iOS Simulator,name=…`) can spuriously stop resolving —
`xcodebuild` reports "Unable to find a device matching the provided
destination specifier" while `simctl` still lists the device (observed
2026-08-06, same UDID that had worked before). The failure exits non-zero
and reads exactly like an iOS build regression, which is the costliest kind
of false negative here (the v0.1.0-spm incident's signature was "macOS
passed, iOS broke").

## Working with other projects

Other projects (RoS-Map; GB-SDK once it moves) reach this fork through
git and through the operator, not through conversation. So every handoff is
recorded in-tree:

1. **Spec first.** New features and anything another project builds on need
   a TAD before code (canon's TAD phase). Place it per canon's binary rule —
   `<subdir>/TAD.md` when the code has one natural home, else
   `docs/tads/<feature>.md`.
2. **Name the owner of each step.** The TAD's *Steps* table says who
   performs each Action and Validate: this project, another project, or the
   operator by hand.
3. **Name the consumers.** Consumers listed in *Client review status* gate
   the TAD — their STATUS:CLEAN is the interface contract sign-off, not an
   informal message.
4. **Record follow-ups elsewhere in *Downstream commitments*.** This is how
   work owned by another repo travels — it reaches the other side on
   `git pull` instead of depending on a session that may not exist anymore.
5. **Append to the *Progress log* when a step actually lands**, with the
   evidence (command + result). An unrecorded verification reads as still
   owed, and someone will redo it.

Requests from other projects arrive through the operator, usually as a
handoff file they point to. Replies go back the same way, or as comments on
the PR.

## Guardrails

- **`iOS/` and `HexFiend/` are excepted from the repository LICENSE.** Never
  add them to an SPM target or any redistributed artifact.
- **`Package.swift`'s target path stays `"Core"`.** Widening it back to `"."`
  reintroduces the resource-scan bug above.
- **`GB_VERSION` in `Package.swift` is a literal pinned to `version.mk`**
  (currently 1.0.5). Re-sync it on upstream version bumps.
- SPM-visible releases get `v*.*.*-spm` tags so consumers can re-pin.
- Consumers must wire `GB_set_rgb_encode_callback` **and**
  `GB_set_pixels_output` before the first `GB_run_frame`; the core calls the
  rgb-encode callback unconditionally and segfaults on NULL.
- `GB_run` returns **8MHz ticks**, not T-cycles ([`Core/gb.h`](Core/gb.h)) —
  on DMG single-speed, T-cycles = ticks ÷ 2. Anything reporting cycle costs
  must state its unit.
