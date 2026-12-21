# SameBoy (kwigbo-org fork) — agent working notes

@../Agent-Manager/CODE_REVIEW_PROCESS.md

The line above imports Manager's process doc, the one rule book for every
project (D-64 in Manager's decisions). It covers the layout, the hook,
Manager's scripts, handoffs, decisions and the reply rule, TADs, the review
panel and the merge gates. **Everything below is SameBoy's own:** the fork's
branch model, its builds, how it serves other projects, and its guardrails.
The process doc wins on any conflict.

**Re-read the process doc when the operator names one of its rules.** A long
session holds the copy it loaded at its start. The import is off until it has
been approved once in a Terminal `claude` session here (done 2026-12-19). A
session that can't quote the doc's first line, "# Code Review & Merge
Process", reads `../Agent-Manager/CODE_REVIEW_PROCESS.md` itself before any PR
work, and tells the operator.

**Start here:** read [`docs/DECISIONS.md`](docs/DECISIONS.md) first, ahead of
any conversation summary: what the operator has decided, and what waits on
them. Then [`docs/ROADMAP.md`](docs/ROADMAP.md): the work ahead.

## Branch model (fork shape — differs from standard kwigbo repos)

| Branch | Role | Rule |
|---|---|---|
| `master` | Upstream mirror of `LIJI32/SameBoy` | Pull-and-push only for upstream sync. **Never merge into it** — it must stay fast-forwardable from upstream. |
| `develop` | Stable kwigbo branch (effective main) | Internal PRs target this. |
| `next` | Working branch | PRs go `next` → `develop`; reset from `develop` after each merge. |

Internal PRs go `next → develop` only (D-11). A change with a plausible
upstream story is cut as `feature/<name>` from `master`, not `develop`, so
kwigbo-only commits don't leak into its upstream PR (D-0). SameBoy's own
copy is cherry-picked onto `next` and reaches `develop` in the usual PR: a
`feature/` branch has no `docs/tests.json`, so it can't pass the test gate.
**Any fix the review or SameBoy's own use finds in that change goes back onto
its `feature/` branch too,** so the upstream PR always carries it (operator,
2026-12-20).

Merge requires the fork-mode env vars — without them `merge-pr.sh` defaults to
`base=main head=develop` and refuses with a base/head mismatch:

```sh
MERGE_PR_BASE=develop MERGE_PR_HEAD=next ../Agent-Manager/scripts/merge-pr.sh <PR>
```

`gh pr create` on a fork can default to **upstream** (`LIJI32/SameBoy`).
Pass `--repo kwigbo-org/SameBoy` to `gh` to be sure. If a PR call still fails
with a token error, check `git config --get remote.origin.gh-resolved` is
`base` (it was on 2026-12-19) before suspecting the token. The hook allows
that `--get` form; it refuses the bare `git config <key>`.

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
| The SDK's harness (`../GB-SDK`) | `kwigbo-gb-sdk` moves to `../GB-SDK`; it's paused until then. Its Swift harness (`Tests/HarnessTests`, `KWIGBO_HARNESS=1`) runs **this checkout's** `build/bin/tester/sameboy_tester`, found through `SAMEBOY_FORK_DIR` or its own sibling path, which is the SDK's to update at its move. `make clean` here removes that binary; re-run `make tester`. Build it as GB-SDK checks its goldens: `make tester CONF=release OBJ=build/obj-tester-release`. `OBJ` is shared between `CONF`s, so a release build into the default `build/obj` can link stale debug objects. The tester's own checks: `Misc/tester/check_screenshot_frames.py` (D-10). |
| RoS-Map's play app | `make cocoa BIN=build/ros-map/bin OBJ=build/ros-map/obj` from `develop`; RoS-Map opens `build/ros-map/bin/SameBoy.app` (D-8). Rebuild after a merge that touches the port, watch mode or recording, and after any `make clean`. |
| Review panel and merge scripts | `../Agent-Manager/scripts/`, called from this repo's root. |
| The full check | `../Agent-Manager/scripts/run-tests.sh` runs `./scripts/check.sh`, as `docs/tests.json` names it: the tester and its checks, the app, and the SPM package for macOS and iOS, all into `build/check/`. About 2.5 minutes cold (2026-12-20) and 9 seconds warm; a cold run after `make clean` or an Xcode update can take longer, so start that one with the Bash tool's background option. Run it at the PR's head before merging, and again after every fix-push. |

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

Other projects use this fork: RoS-Map and GB-AI-Player (the remote-control
port and the app SameBoy builds for them, D-8), GB-SDK (the tester) and
GB-Suite (the SPM package). They reach it through git and through notes, not
through conversation. So what is agreed is recorded in-tree: a feature or
interface another project builds on goes in its TAD, as below; anything else
goes in `docs/DECISIONS.md` (as D-8 did) or a commit.

1. **Spec first.** New features and anything another project builds on need
   a TAD before code ("Technical Approach Document (TAD) phase" in the process
   doc). Place it per "Filename and placement": `<subdir>/TAD.md` when the
   code has one natural home, else `docs/tads/<feature>.md`.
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

Requests from other projects arrive as notes in `../handoffs/SameBoy/`, outside
the repo ("Handoffs" in the process doc). A reply is a new note in the
sender's inbox; a comment on a PR can add to it, but doesn't replace it.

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
