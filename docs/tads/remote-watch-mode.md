# TAD — a watch-only connection for the remote-control port (Cocoa)

**Status:** Steps 0–2 complete (2026-12-03), PR #21; awaiting merge. Gates: the panel, RoS-Map's
consumer review and the operator's go.
**Extends:** [`remote-control.md`](remote-control.md), the port's shipped
TAD (#14, `108a84c`). That TAD is frozen as the record of revisions 1–3, so
this extension is a new TAD, per canon's post-merge rule. Decisions carry
on that TAD's numbering (D16–D19). D1–D15 below mean that TAD's decisions,
and those this TAD doesn't amend still hold.
**Requested by:** RoS-Map lane (`kwigbo-org/RoS-Map`), 2026-12-03, through
the operator.
**Implementation host:** the operator's Mac only (`make cocoa`).
**Placement:** `docs/tads/remote-watch-mode.md`, beside the TAD it extends.
**Drafted by:** the SameBoy lane, 2026-12-03.
**Line references** are to `develop` at `c045046`.

## Problem

The agent in RoS-Map plays Metroid II through the port and keeps missing
jumps over acid. The operator offered to play the same stretch so the agent
can learn from them. The agent needs the game's memory every frame while the
operator plays: the keys the game read (`$FF80`), Samus's pose and
position, and the enemies.

Today it can't. Under D7, while any client is connected, the remote mask is
the only writer of key state. A client that only reads still takes the
keyboard and controller away, and the title shows " (remote)". RoS-Map
tried it: the operator's controller did nothing until the reader
disconnected. Connecting only now and then doesn't work either: each connect
holds the keys released for at least a frame, which breaks a held jump.

## Decisions

| # | Decision | Rationale |
|---|---|---|
| D16 | **A connection is either *controlling* or *watch-only*, fixed by its first line.** `HELLO` opens a controlling connection, exactly as in the shipped TAD. `HELLO watch` opens a watch-only one. A watcher may send `HELLO watch`, `FRAME`, `WAIT`, `READ`, `READ_DIRECT` and `BYE`. `KEYS`, `PAUSE`, `RESUME` and `STEP` reply `ERR watch only` and change nothing (arguments aren't checked). The mode can't change: a later `HELLO` in the other form replies `ERR bad argument`. **D3 is amended:** its first-line rule now accepts exactly `HELLO` or `HELLO watch`, and every other first line is still closed with no reply. D3's other rules are unchanged: one connection at a time, of either kind, so a watcher and a controller never run together, and the second gets `ERR busy`. | RoS-Map wants to record the operator's play frame by frame. Fixing the mode in the first line means a watcher can never take the controls, even by mistake. RoS-Map's recorder refuses a port that doesn't accept `HELLO watch`. |
| D17 | **D7's keypad ownership applies only to a controlling connection, and starts at its `HELLO`, not at `accept()`.** For a watcher, GBView's input paths stay live (keyboard, controller, faux analog, rapid fire, mouse). The mask is never applied, faux analog is left alone, and bounce emulation stays as the user set it. A watcher's disconnect touches nothing: no release, no bounce toggle, no flicker in a held key. A connection that hasn't sent its first line holds nothing either, so the keypad moves a step later than in the shipped TAD (accept → `HELLO`). This doesn't change what a controlling client sees: the mask still takes effect from the next frame boundary after `KEYS` (D7). Implementation note: `acceptClient` (`Cocoa/GBRemoteControl.m:279`) must stop clearing the pending "release keys" flag. Take a controller that disconnects while emulation is stopped, followed by a watcher that connects before the next drain. Clearing the flag would skip the release drain. `_keyMask` is already 0 by then, but the core would keep the last mask the controller's drain applied, and bounce emulation would stay off, for the whole watch session, because a watcher's drains never touch the keypad. | The operator plays normally while being watched, which is the point. Taking the keypad at `HELLO` is what lets one listener serve both kinds of client, since the kind is known only then. It also means a cross-protocol request (D3) never takes the keypad, even for an instant. |
| D18 | **Indicator:** the title shows " (watched)" for a watch-only connection and " (remote)" for a controlling one (D12), from the `HELLO`. | The operator can tell at a glance whether the keyboard is theirs. |
| D19 | **Versions:** plain `HELLO` still replies `OK sameboy-remote 1`. `HELLO watch` replies `OK sameboy-remote 2 watch`. A port without this TAD closes a `HELLO watch` connection with no reply (D3), which a client reads as "no watch mode". **No `WATCH` subscription for now** (operator decision, 2026-12-03). A watcher pipelines `WAIT 1` + `READ` instead (see "Watching every frame"), which samples every frame with no new command. | RoS-Map's client compares the plain reply to `OK sameboy-remote 1` exactly, so it can't change without breaking the shipped consumer. Version 2 names the surface a watcher gets. A subscription would add the protocol's only unsolicited line, against D4's one reply per command, and would add a new output-rate limit, for something the existing commands already do. It can come later as version 3 if pipelining proves not enough. |

## Proposed design surface

| Command | Watcher's reply |
|---|---|
| `HELLO watch` (first line) | `OK sameboy-remote 2 watch` (D19) |
| `HELLO watch` (later) | `OK sameboy-remote 2 watch` |
| `HELLO` (later) | `ERR bad argument` (D16) |
| `FRAME`, `WAIT`, `READ`, `READ_DIRECT`, `BYE` | As for a controlling client. `FRAME` never reports `paused`, since a watcher can't pause. |
| `KEYS`, `PAUSE`, `RESUME`, `STEP` | `ERR watch only`, nothing changed (D16) |

On a controlling connection, `HELLO watch` after the first line replies
`ERR bad argument`. The error list gains `watch only`.

**Watching every frame.** `WAIT n` counts from the boundary at which it's
dequeued (D4), and a `WAIT` that completes lets the commands behind it run
at that same boundary (`frameBoundary:` then `executeQueueLocked:`,
`Cocoa/GBRemoteControl.m:159-174`). So with pipelined pairs (`WAIT 1`,
`READ …`, `WAIT 1`, `READ …`, …) each `READ` runs at a frame boundary and
the next `WAIT 1` ends at the very next one, as long as the queue never runs
dry. A lock-step client sees only about every other frame, because its next
`WAIT 1` arrives after the boundary it was meant to catch. The watcher
should keep a few dozen pairs in flight and top them up as replies arrive.

Each `WAIT` reply carries the frame number its `READ`s belong to, so a gap
would show. Several `READ`s queued behind one `WAIT 1` all run at the same
boundary, so a watcher's multi-region snapshot is consistent without
pausing, which it can't do. Step 1 check 6 proves both. D10 still applies:
if the operator pauses, the whole pipeline answers `ERR not running` (the
`WAIT`s and the `READ`s), and the watcher refills it once `FRAME` reports
`running` again.

```
> HELLO watch
< OK sameboy-remote 2 watch
> WAIT 1
> READ FF80 2
> WAIT 1
> READ FF80 2
< OK 5001
< OK 1000
< OK 5002
< OK 1010
```

The code changes are all in `Cocoa/`:

- `GBRemoteControl.m`:
  - the connection's mode is set from its first line;
  - the keypad, the title and `connectionChanged` follow the `HELLO`, not
    the accept;
  - the watch-only replies;
  - the `acceptClient` fix (D17).
- `Document.m`: the " (watched)" title.
- `GBView.m`: the guard asks "controlled", not "connected".

There's no change to `Core/`, so the SPM package and the iOS build aren't
touched.

## Steps

| # | Host | Action | Validate | Rollback |
|---|---|---|---|---|
| 0 | Mac | This TAD, in PR #21 from `next` to `develop`. Step 1 lands as follow-up commits on the same PR (canon's in-repo pattern). | The panel returns STATUS:CLEAN. RoS-Map posts STATUS:CLEAN as consumer. The operator says go. | Close the PR. |
| 1 | Mac | Watch-only connections (D16–D19), as in the design surface. The checks go in `Misc/remote_control/check_watch.py`. | Automated, against `joyprobe.gb` (`Misc/remote_control/`):<br>**1)** `HELLO watch` replies `OK sameboy-remote 2 watch`, and plain `HELLO` still replies `OK sameboy-remote 1`.<br>**2)** From a watcher, `KEYS 10`, `PAUSE`, `RESUME` and `STEP 1` each reply `ERR watch only`. `FRAME` keeps rising, and the probe's latches show no key.<br>**3)** While a watcher is connected, a second connection of either kind gets `ERR busy`.<br>**4)** In both modes, a later `HELLO` in the other form replies `ERR bad argument`.<br>**5)** The shipped TAD's Step 2 and Step 3 checks still pass unchanged, so a controlling client behaves as before.<br>**6)** 600 frames of pipelined `WAIT 1` plus two `READ`s, at normal speed. The two `READ`s are the probe's frame counter `C002` and its late latch `C010`–`C011`. No `WAIT` frame number is skipped. The counter read behind each `WAIT` always agrees with that frame number, at the offset fixed by the first sample, so the two reads came from the same boundary.<br>By hand (operator), with a watcher connected:<br>**7)** The title shows " (watched)", and keyboard, controller, rapid fire and mouse-control A all work.<br>**8)** Holding A, `READ` of the probe's latch shows A on the frames it's held.<br>**9)** With a direction held while the watcher disconnects, there's no release and no flicker in the probe's latches. | Revert the step's commits. Plain `HELLO` behaviour is untouched. |
| 2 | Mac (RoS-Map lane) | The consumer check: `tools/brain/record.py` records the operator playing Metroid II through `HELLO watch`. | The operator plays while it records, and their controller works throughout. The recording's frame numbers have no gaps outside a menu pause, and its `$FF80` values match the buttons pressed. RoS-Map posts STATUS:CLEAN on #21 before it merges. | — |

## Client review status

- [x] RoS-Map (game server lane): STATUS:CLEAN at `f588283`, then
  re-confirmed at `8d22557` after the move into this TAD (both relayed on
  #21). It accepted:
  - D19's pipelined `WAIT 1` + `READ` in place of a `WATCH` subscription;
  - D17's keypad hand-over at `HELLO`;
  - the move into a new TAD.

  Its one ask, that check 6 prove several `READ`s behind one `WAIT` come
  from the same boundary, is in Step 1 check 6. It runs Step 2.
- [x] SameBoy lane: drafted this TAD from RoS-Map's request.

## Downstream commitments

- **RoS-Map:**
  - `tools/brain/record.py` opens with `HELLO watch`, and refuses a port
    without it (D19).
  - It keeps its `WAIT 1` + `READ` pipeline full, and refills it after
    `ERR not running`.
  - It runs Step 2.
  - Its controlling client (`tools/sameboy_remote.py`) needs no change.

## Progress log

- 2026-12-03: drafted by the SameBoy lane from RoS-Map's request, first as
  revision 4 inside `remote-control.md`, on PR #21. D19 rests on reading
  `executeQueueLocked:`. It was measured the same day against the shipped
  port (`c045046`, plain `HELLO`, `joyprobe.gb`), keeping 40 pairs of
  `WAIT 1` + `READ C002 1` in flight. Result: 600 samples in 10.1 s, with
  no gap in the `WAIT` frame numbers and none in the probe's own frame
  counter.
- 2026-12-03: operator decision on D19: no `WATCH` subscription for now.
- 2026-12-03: panel round 1 at `f588283`: 1 of 4 CLEAN. All findings were
  valid wording fixes, and all are made:
  - D3's amendment is now explicit (Codex HIGH, sonnet MEDIUM);
  - D16's list of allowed commands says `HELLO watch`;
  - `watch only` is added to the error list;
  - D17's note says precisely what's left behind;
  - the review status doesn't rely on an out-of-repo file.

  RoS-Map's consumer review (STATUS:CLEAN at `f588283`) is folded in too.
- 2026-12-03: panel round 2 at `971f763`: CLEAN by majority (3 of 4).
  - **Codex's dissent, valid:** canon freezes a TAD once its
    implementation has merged, and extensions go in a new TAD. So the
    content moved here, and `remote-control.md` is restored to its merged
    text.
  - Steps 5–6 became Steps 1–2. Nothing else changed in substance.
- 2026-12-03: panel round 3 at `8d22557`: CLEAN (4 of 4). RoS-Map
  re-confirmed CLEAN at `8d22557`. Operator go.
- 2026-12-03: **Step 1 landed.**
  - `GBRemoteControl.m`:
    - The connection's mode (none, control or watch) is set by the socket
      thread from the first line. The title and `connectionChanged` follow
      it.
    - `applyKeysLocked:` touches the keypad only in control mode.
    - A watcher's disconnect sets no release.
    - `acceptClient` no longer clears a pending release (D17).
    - The watch-only replies, and the fixed mode.
  - `Document.m`: " (watched)".
  - `remoteControlConnected` became `remoteControlled`, and GBView's eleven
    guards use it.
  - Validation: `make cocoa` builds clean. The app ran `joyprobe.gb` with
    `-GBRemoteControlPort 8768`.
    - `Misc/remote_control/check_watch.py`: 17 of 17 pass, covering checks
      1–4 and 6. Check 6: 600 frames (188–787) in 10.1 s, no gap, 0
      counter mismatches. The hand-over also passes: a controller holding
      A disconnects abruptly, and a watcher that connects at once sees A
      released.
    - Check 5: the Step 2 and Step 3 suites (`check_frames_reads_keys.py`,
      `check_pause_step.py`) pass unchanged.
    - New by-hand helper: `Misc/remote_control/remote_watch.py`.
  - **Still owed (operator, by hand):** checks 7–9.
- 2026-12-03: **Step 1 complete.** The operator ran checks 7–9 by hand
  with `remote_watch.py` against `joyprobe.gb` on the `07f4aa9` build:
  - **7:** the title showed " (watched)" and cleared after. Every button
    and direction, keyboard and controller, reached the game while
    watched.
  - **8:** held A read a steady `A` for six straight rounds of 30 frames,
    and B, Start and Up likewise.
  - **9:** with `--reconnect`, a held Right read `Right` through 19
    consecutive watcher disconnects and reconnects, with no release and no
    flicker.

  Step 2, RoS-Map's consumer check, is next.
- 2026-12-03: **Step 2 complete. RoS-Map STATUS:CLEAN at `39ce963`**
  (consumer comment on #21).
  - `tools/brain/record.py` watched the operator play Metroid II from the
    F:0,4 save to A:0,8 and back: 16,112 frames, with the operator's own
    controller live throughout.
  - The `WAIT` frame numbers ran 437–16549 with no gap.
  - All 104 ground A presses in `$FF80`/`$FF81` started a jump on the same
    frame.
  - Each frame's six `READ`s agreed with each other.
  - Two operator notes, outside this TAD:
    - Already-open documents don't claim a port that frees up; per D9, only
      a newly opened one does. So a restored extra window can hold the
      port.
    - A watcher should tell a closed port (the document closed or
      reloaded) from one that refuses `HELLO watch`.
