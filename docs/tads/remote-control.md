# TAD — a remote-control port for the SameBoy app (Cocoa)

**Status:** revision 4 proposed (2026-12-03): a watch-only connection
(D16–D19, Steps 5–6), requested by RoS-Map so the agent can read memory
while the operator plays. Gated like revision 3: the panel, RoS-Map's
consumer review and the operator's go. Revisions 1–3 shipped: they merged
to `develop` in #14 (`108a84c`, 2026-12-01), with every step and consumer
gate passed (see the Progress log). One item from them is open: D7's known
limit on in-progress key bounces. It closes once the core change staged in
review-only #17 is submitted to and accepted by `LIJI32/SameBoy`, and an
upstream sync brings it to `develop`. Revision 3 was revision 2 by the
RoS-Map lane, with the SameBoy lane's round-2 review (R1, R2, C1–C4)
folded in.
**Requested by:** RoS-Map lane (`kwigbo-org/RoS-Map`), for its game server:
an agent plays Metroid II with the buttons alone while the operator watches
it in the SameBoy app.
**Implementation host:** the operator's Mac only (`make cocoa`). See
[`../../CLAUDE.md`](../../CLAUDE.md) for the two-host split.
**Placement:** `docs/tads/remote-control.md`, the first file in
`docs/tads/`. The code lives in `Cocoa/`, but the protocol is meant to be
frontend-neutral (SDL or kwigboy could serve it later).
**Drafted by:** the RoS-Map agent (revisions 1–2) and the SameBoy lane
(revision 3), 2026-12-01.
**Line references** are to `develop` at `2764e24` (upstream 1.0.5).

## Problem

RoS-Map is building a game server that lets an agent play a game from
outside the emulator. The agent decides from the game's memory (never the
screen) and acts only by pressing buttons. Today the server can drive only
a headless core in its own process (`libsameboy` over ctypes), so the
operator can't watch the game in a real emulator window.

The operator wants to watch it play in the SameBoy app, and later on
kwigboy. The app needs a small, local, opt-in port through which another
process can:

- read memory;
- hold buttons;
- count frames;
- pause and single-step.

That's all it needs. The port carries no writes, no save states and no
cheats: the agent must play the game honestly, and the port must make
anything else impossible rather than merely discouraged.

## Decisions

| # | Decision | Rationale |
|---|---|---|
| D1 | **The protocol has no command that changes the game's state, except buttons.** No memory write, no save or load state, no cheats, no rewind, no reset. The operator's own menu actions (reset, save state and so on) are untouched. | This is the consumer's rule ("buttons only, no cheats, no position writes, no save states"). Leaving the commands out makes the rule hold by construction. Anything that needs cheats stays on RoS-Map's headless core. The operator's actions are the operator's, not the agent's. |
| D2 | **Off by default; turned on by the user default `GBRemoteControlPort` (integer, 0 or absent = off):** `defaults write com.github.liji32.sameboy GBRemoteControlPort -int 8765`. No preferences UI in v1. | It changes nothing for anyone who doesn't opt in. A user default survives launches via Finder or `open`. The fork shares the bundle id with upstream, which is harmless, because upstream builds ignore the key. |
| D3 | **Listen on 127.0.0.1 only, TCP, one client at a time. The first line must be `HELLO`.** A second connection gets `ERR busy` and is closed. If a connection's first line is anything other than `HELLO`, it is closed with no reply and nothing executed. (Revised for C3.) Revision 4 (D16) allows exactly one other first line, `HELLO watch`; every other first line is still closed this way. | It's local tooling. Loopback only keeps it off the network, and one client avoids two controllers fighting over the keypad. Requiring `HELLO` first defeats cross-protocol requests from other local software, such as a web page's `fetch("http://127.0.0.1:8765")`, whose body would otherwise be parsed line by line. The request fails at `POST / HTTP/1.1`. |
| D4 | **The protocol is line-based ASCII text: one command per line, one reply line per command, starting `OK` or `ERR`. Commands execute and are answered strictly in arrival order.** A command doesn't start until the one before it has replied, so a pending `WAIT` holds up everything behind it, `PAUSE` included. (Revised for C2.) | It's trivial to drive from Python's standard library or `nc`, and easy to read in a log. Clients may pipeline commands. Strict ordering makes a pipelined session mean the same as a lock-step one. A client that wants to stop early uses `STEP` instead of `WAIT`. |
| D5 | **Game access happens in the `-run` loop, at the frame boundary, on the emulation thread.** The vblank callback only counts the frame and sets a "frame ended" flag. Every callback counts as one frame, whatever its type: all five `GB_vblank_type_t` values (`Core/display.h:18-24`), namely `NORMAL_FRAME`, `LCD_OFF`, `ARTIFICIAL`, `REPEAT` and `SKIPPED_FRAME`. `REPEAT` replaces a normal frame rather than adding one. `ARTIFICIAL` stands in for a frame: on DMG STOP it fires after a full `LCDC_PERIOD`, and on LCD turn-on it fires only if at least 10 lines have passed since the last callback (`Core/display.c:1594-1597`, `Core/memory.c:1520-1523`). So `FRAME` counts frames the core delivered, not exact 70224-cycle periods. The frame hook goes before `vblankWithType:`'s early return on `SKIPPED_FRAME` (`Document.m:374-379`). After each `GB_run` call, the loop checks the flag and, if set, drains the remote command queue. The socket thread parses lines and queues them, and answers only under D10's rule. | `GB_run` returns right after the step that raised vblank, so the loop sees the exact frame boundary without blocking inside the callback. `_pendingAtomicBlock` keeps being serviced as before, so main-thread `performAtomicBlock:` callers (`Document.m:1951`) never wait on the remote. |
| D6 | **`READ` uses `GB_safe_read_memory`** (the CPU's view, no side effects). **`READ_DIRECT` uses `GB_get_direct_access`** with this mapping: `cart_ram` → `GB_DIRECT_ACCESS_CART_RAM`, `wram` → `GB_DIRECT_ACCESS_RAM` (all banks; 8 KiB on DMG, 32 KiB on CGB), `vram` → `GB_DIRECT_ACCESS_VRAM`, `hram` → `GB_DIRECT_ACCESS_HRAM`, `oam` → `GB_DIRECT_ACCESS_OAM`. There is no `io` region: registers are read with `READ FFxx`. | A plain `GB_read_memory` can trigger I/O side effects. Some `GB_DIRECT_ACCESS_IO` registers don't read correctly raw (`Core/gb.h`). The consumer needs the cartridge's battery RAM (the game's save) regardless of the current bank, to build kwigboy's copy of the game's memory. |
| D7 | **While a client is connected, the remote mask is the only writer of key state. A mask set at a boundary is in effect for the next frame, including the first frame of a `STEP` and the first frame after emulation restarts.** (Revised for R1.) The emulation thread calls `GB_set_key_mask(gb, mask)` every time it drains the queue, in both the paused and the running branch, and once before the first `GB_run` after `-run` starts. `GB_key_mask_t` is `1 << GB_key_t`, the same layout as `KEYS`. The setter loops over the 8 keys, storing each and setting `inputs_changed`, which the emulation thread applies at its next joypad step (upstream `db6dc6c`). Key-bounce bookkeeping runs only for keys whose state changes, so re-applying a steady mask is cheap (`Core/joypad.c:184-196`). While connected, GBView's game-input paths do nothing. That covers every key-state write in `GBView.m`: keyboard key down and up, controller input and rapid-fire A/B in `-flip` (the `GB_set_key_state_for_player` call sites, lines 371–818), and mouse-control A in `-mouseDown:`/`-mouseUp:` (the `GB_set_key_state` calls at lines 863 and 872). Non-key inputs are out of scope and stay local. The MBC7 tilt sensor (`GB_set_accelerometer_values`, lines 660–894) is one, and it doesn't affect a game without MBC7. App hotkeys that aren't Game Boy buttons keep working. While connected, the core's switch-bounce emulation is also off (`GB_set_emulate_joypad_bouncing(gb, false)`, operator decision 2026-12-01), so a changed key reads cleanly from the first instruction of the next frame, even in a vblank-time joypad read. **Known limit** (operator decision 2026-12-01: document, don't change `Core/` here): turning bouncing off doesn't cancel a bounce already in progress, so a *local* key changed within about 0.5 ms of emulated time before the remote's first frame can still flicker on that frame. The core fix is under upstream review in #17. On disconnect, `GB_set_key_mask(gb, 0)` clears the mask, bounce emulation comes back on, and local input works again. | The agent needs exact control of how many frames a button is held. Mixing local and remote input, even for part of a frame, would make its timing unreproducible. Applying the mask only after a frame ended would hold a stepped button one frame short. The operator takes back control by closing the client. The title shows why the keyboard is ignored (D12). |
| D8 | **Remote pause lives in the `-run` loop, not in the callback.** Before each `GB_run`, if the remote has paused and has no frames left to step, the loop waits on a condition variable with a short timeout (10 ms). The socket thread signals it when a command arrives. On each wake the loop services `_pendingAtomicBlock`, drains the command queue (applying the mask, D7) and checks `_running`. `STEP n` lets exactly n frames run, counted by the frame-ended flag, then waits again. The remote-pause flag belongs to the remote object, not to `_running`. So a remote `PAUSE` survives an operator pause or resume, a screenshot, a reset and any other `-stop`/`-start`. When emulation restarts, the loop checks the flag before its first `GB_run`, so no frame runs. Audio simply underruns (silence) while paused. | It's frame-exact, the main thread is never blocked (the battery-save timer, reset, state saves and closing all keep working), and `-stop` needs no special wakeup, because the timed wait sees `_running` go false. Resuming after a long pause doesn't race to catch up: `GB_timing_sync` resyncs when it's far behind (`Core/timing.c:83-96`). |
| D9 | **The listener lives with the document, not with emulation.** It's created when the document's window is set up, if the port is enabled and no other document holds it. It's torn down in `-close` (`Document.m:1398`), which disconnects the client and frees the port. The next document opened claims it. A document that's already linked (master or slave) when it's created doesn't claim the port. | `-stop`/`-start` bracket routine actions (reset, pause, screenshots, cheats, cart swap, reload), so tying the port to them would drop the agent on a screenshot. One document per port keeps it unambiguous. |
| D10 | **What answers while emulation isn't running.** "Not running" means any of: `-run` has exited (operator pause, any `-stop`/`-start` action, the ROM reloading); the debugger is stopped (`GB_debugger_is_stopped`); or the holder is link-cabled to another document (`_master` or `_slave` set). (Revised for R2.) A remote pause doesn't count: the loop is still live then. `HELLO`, `FRAME`, `KEYS`, `PAUSE`, `RESUME` and `BYE` always answer. `KEYS`, `PAUSE` and `RESUME` set state that takes effect at the next frame boundary. The frame-dependent commands (`WAIT`, `STEP`, `READ`, `READ_DIRECT`) reply `ERR not running`, including any already queued or waiting when emulation stops. **One owner answers at a time** (revised for C1). The queue and a "loop live" flag share one lock. The run loop sets the flag (under the lock) on entry to the single-core branch of `-run` and clears it on exit, and it drains only while holding the lock. Every 100 ms, the socket thread takes the lock. If the loop isn't live, or the debugger is stopped, or the document is linked, the socket thread answers *everything* queued, in order: the always-answerable commands normally, the frame-dependent ones with `ERR not running`. | It's simple, predictable and never hangs. The client retries: RoS-Map's game server treats `ERR not running` as "wait and try again". An operator pause during an agent's run is the operator's prerogative. Without one lock, both threads could answer, and the D4 ordering could break. Linking a cable sends `-run` down its two-core branch (`Document.m:545`), or makes the holder a slave whose own `-run` never runs. Neither drives the remote hooks, so without this rule a `WAIT` would hang while `_running` looked normal. |
| D11 | **`FRAME` also reports the run state:** `OK <frames> running`, `OK <frames> paused` (remote pause), or `OK <frames> stopped` (D10's "not running", linked included). | One command tells the client whether reads will work and why they don't, without a separate status command. |
| D12 | **Indicator:** the window title gets " (remote)" while a client is connected, set on the main thread. | It explains why the keyboard does nothing (D7). |
| D13 | **The app's turbo and speed settings apply as usual.** | Skipped turbo frames are counted (D5), so `FRAME` and `WAIT` stay right at any speed. |
| D14 | **The protocol carries a version, starting at `1`, returned by `HELLO`.** | It lets a client refuse a port it doesn't understand, and lets the protocol grow (a screen command, say) without breaking anyone. |
| D15 | **It ships on `develop` via `next`, not on a feature branch from `master`.** | It's a kwigbo feature with no upstream story for now. |
| D16 | **Revision 4: a connection is either *controlling* or *watch-only*, fixed by its first line.** `HELLO` opens a controlling connection, exactly as in revisions 1–3. `HELLO watch` opens a watch-only one. A watcher may send `HELLO watch`, `FRAME`, `WAIT`, `READ`, `READ_DIRECT` and `BYE`. `KEYS`, `PAUSE`, `RESUME` and `STEP` reply `ERR watch only` and change nothing (arguments aren't checked). The mode can't change: a later `HELLO` in the other form replies `ERR bad argument`. D3's first-line rule now accepts exactly `HELLO` or `HELLO watch`. D3's other rules are unchanged: one connection at a time, of either kind, so a watcher and a controller never run together, and the second gets `ERR busy`. | RoS-Map wants to record the operator's play frame by frame, to learn the jumps the agent keeps missing. Today any connection takes the keypad (D7), so even a reader takes the operator's controller away. Reconnecting briefly doesn't work either, because each connect holds the keys released for at least a frame. Fixing the mode in the first line means a watcher can never take the controls, even by mistake. RoS-Map's recorder refuses a port that doesn't accept `HELLO watch`. |
| D17 | **D7's keypad ownership applies only to a controlling connection, and starts at its `HELLO`, not at `accept()`.** For a watcher, GBView's input paths stay live (keyboard, controller, faux analog, rapid fire, mouse). The mask is never applied, faux analog is left alone, and bounce emulation stays as the user set it. A watcher's disconnect touches nothing: no release, no bounce toggle, no flicker in a held key. A connection that hasn't sent its first line holds nothing either, so the keypad moves a step later than in revision 3 (accept → `HELLO`). This doesn't change what a controlling client sees: the mask still takes effect from the next frame boundary after `KEYS` (D7). Implementation note: `acceptClient` must stop clearing the pending "release keys" flag. If a controller disconnects while emulation is stopped and a watcher connects before the next drain, clearing it would skip the release drain. `_keyMask` is already 0 by then, but the core would keep the last mask the controller's drain applied, and bounce emulation would stay off, for the whole watch session, because a watcher's drains never touch the keypad. | The operator plays normally while being watched, which is the point. Taking the keypad at `HELLO` is what lets one listener serve both kinds of client, since the kind is known only then. It also means a cross-protocol request (D3) never takes the keypad, even for an instant. |
| D18 | **Indicator:** the title shows " (watched)" for a watch-only connection and " (remote)" for a controlling one (D12), from the `HELLO`. | The operator can tell at a glance whether the keyboard is theirs. |
| D19 | **Versions:** plain `HELLO` still replies `OK sameboy-remote 1`. `HELLO watch` replies `OK sameboy-remote 2 watch`. A revision-3 port closes a `HELLO watch` connection with no reply (D3), which a client reads as "no watch mode". **No `WATCH` subscription for now** (operator decision, 2026-12-03). A watcher pipelines `WAIT 1` + `READ` pairs instead (see "Watching every frame" below), which samples every frame with no new command. | RoS-Map's client compares the plain reply to `OK sameboy-remote 1` exactly, so it can't change without breaking the shipped consumer. Version 2 names the surface a watcher gets. A subscription would add the protocol's only unsolicited line, against D4's one reply per command, and would add a new output-rate limit, for something the existing commands already do. It can come later as version 3 if pipelining proves not enough. |

## Proposed design surface

Connection: TCP `127.0.0.1:<GBRemoteControlPort>`. The first line must be
`HELLO`, or `HELLO watch` for a watcher (D3, D16). Addresses, offsets, the key mask and the bytes in replies are
hex without `0x`. Lengths (`len`), frame counts and `n` are decimal. So
`READ C000 4096` reads 4096 bytes. Commands run strictly in order (D4).

| Command | Reply | Meaning |
|---|---|---|
| `HELLO` | `OK sameboy-remote 1` | Protocol name and version (D14). Required as the first line (D3). |
| `FRAME` | `OK <frames> running\|paused\|stopped` | Frames since the document opened (every vblank, D5), and the run state (D11). |
| `KEYS <mask>` | `OK` | Hold this mask for every frame from the next one on, including the first frame of a `STEP` (D7). Bit i = `GB_key_t` i: 0 Right, 1 Left, 2 Up, 3 Down, 4 A, 5 B, 6 Select, 7 Start. `KEYS 0` releases all. The core refuses two opposing directions at once (`Core/joypad.c`), so a mask with both Left and Right, or both Up and Down, reads as Right or Up respectively. |
| `WAIT <n>` | `OK <frames>` | Reply after n more frames have run (n ≥ 1). It blocks later commands until it replies (D4). Not while remote-paused: `ERR paused` (use `STEP`). |
| `READ <addr> <len>` | `OK <hex bytes>` | `GB_safe_read_memory` for addr…addr+len−1, all at the same frame boundary. 1 ≤ len ≤ 4096, no wrap past `FFFF`. Separate `READ`s while running may come from different frames; for a consistent snapshot across reads, `PAUSE` first (D8). |
| `READ_DIRECT <region> <offset> <len>` | `OK <hex bytes>` | `cart_ram`, `wram`, `vram`, `hram` or `oam` (D6); offset and length bounded by the region's size; 1 ≤ len ≤ 4096. |
| `PAUSE` | `OK <frames>` | Remote pause from the next frame boundary (D8). When emulation is stopped it replies at once, and the pause holds when emulation restarts. |
| `STEP <n>` | `OK <frames>` | While remote-paused: run n frames, then pause again. Otherwise `ERR not paused`. |
| `RESUME` | `OK <frames>` | Clear the remote pause. |
| `BYE` | `OK` | Clear the mask, clear the remote pause, close. |
| (anything else) | `ERR <reason>` | `unknown command`, `bad argument`, `busy`, `not running`, `paused`, `not paused`, and from revision 4 `watch only` (D16). |

A short exchange, to show the shape (frame numbers illustrative):

```
> HELLO
< OK sameboy-remote 1
> PAUSE
< OK 1203
> FRAME
< OK 1203 paused
> READ D089 1
< OK 47
> KEYS 10
< OK
> STEP 12
< OK 1215
> KEYS 0
< OK
> RESUME
< OK 1215
```

### Revision 4: watch-only connections

| Command | Watcher's reply |
|---|---|
| `HELLO watch` (first line) | `OK sameboy-remote 2 watch` (D19) |
| `HELLO watch` (later) | `OK sameboy-remote 2 watch`; plain `HELLO` replies `ERR bad argument` (D16) |
| `FRAME`, `WAIT`, `READ`, `READ_DIRECT`, `BYE` | As for a controlling client. `FRAME` never reports `paused`, since a watcher can't pause. |
| `KEYS`, `PAUSE`, `RESUME`, `STEP` | `ERR watch only`, nothing changed (D16) |

On a controlling connection, `HELLO watch` after the first line replies
`ERR bad argument`.

**Watching every frame.** `WAIT n` counts from the boundary at which it's
dequeued (D4), and a `WAIT` that completes lets the commands behind it run
at that same boundary. So with pipelined pairs (`WAIT 1`, `READ …`,
`WAIT 1`, `READ …`, …) each `READ` runs at a frame boundary and the next
`WAIT 1` ends at the very next one, as long as the queue never runs dry. A
lock-step client, by contrast, sees about every other frame, because its
next `WAIT 1` arrives after the boundary it was meant to catch. The
watcher should keep a few dozen pairs in flight and top them up as the
replies arrive. Each `WAIT` reply carries the frame number its `READ`s
belong to, so a gap would show. Several `READ`s queued behind one `WAIT 1` all run at the same boundary, so a watcher's multi-region snapshot is consistent without pausing, which it can't do. Step 5 check 6 proves both. D10 still
applies: if the operator pauses, the whole pipeline answers
`ERR not running` (the `WAIT`s and the `READ`s), and the watcher refills
it once `FRAME` reports `running` again.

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

The run loop, single-core branch only, in outline. This is a sketch for
the reviewers, not code to paste. `drain()` takes the queue lock (D10),
executes queued commands in order, and applies `GB_set_key_mask` (D7):

```
remote.setLoopLive(true)                 // under the queue lock (D10)
remote.drain()                           // applies the mask before the first frame (D7)
while (_running) {
    if (remote && remote.pausedWithNoSteps) {
        remote.timedWait(10 ms)          // condition variable, signalled on new command
        service _pendingAtomicBlock
        remote.drain()                   // applies the mask, so STEP's first frame has it
        continue                         // re-checks _running
    }
    rewind or GB_run(&_gb)               // vblank callback: frames++, frameEnded = true
    if (remote && frameEnded) {
        frameEnded = false
        remote.frameBoundary()           // WAIT/STEP counting, then drain()
    }
    service _pendingAtomicBlock
}
remote.setLoopLive(false)                // under the queue lock; socket thread takes over
```

The code is new files `Cocoa/GBRemoteControl.h/.m`, which the Makefile picks
up through `ls Cocoa/*.m`. `Document.m` gets small hooks:

- create the listener at window setup and close it in `-close` (D9);
- the frame counter before `vblankWithType:`'s early return (D5);
- the loop changes above (D5, D7, D8, D10);
- the title (D12).

`GBView.m` gets a "remote connected" guard on its game-input paths (D7). No
change to `Core/`, so the SPM package and the iOS build aren't touched.

## Steps

| # | Host | Action | Validate | Rollback |
|---|---|---|---|---|
| 0 | Mac | This TAD at `docs/tads/remote-control.md`, in a PR from `next` to `develop`. Steps 1–3 land as follow-up commits on the same PR (canon's in-repo TAD pattern). | Panel returns STATUS:CLEAN on the TAD. RoS-Map posts STATUS:CLEAN as consumer (Client review status). The operator says go. | Close the PR. |
| 1 | Mac | Add the listener and the command queue (`GBRemoteControl`), tied to the document's life, with the user default gate and the `HELLO`-first rule (D2, D3, D9). | `make cocoa` builds. With the default unset, `nc 127.0.0.1 8765` is refused. With it set, `HELLO` replies `OK sameboy-remote 1`, and a second connection gets `ERR busy`. `printf 'POST / HTTP/1.1\r\n\r\nKEYS 80\n' \| nc 127.0.0.1 8765` closes with no reply and no button pressed. Closing the document frees the port, and the next document opened claims it. | Revert the files; the default does nothing without the code. |
| 2 | Mac | The frame boundary in `-run`: frame count, `READ`, `READ_DIRECT`, `KEYS` via `GB_set_key_mask`, `WAIT`; the GBView input guard; the title (D4–D7, D12). | A stdlib Python client in the fork (`Misc/remote_control/check_frames_reads_keys.py`, added after the merge; see the 2026-12-02 log entry) checks six things against a running ROM. **1)** `FRAME` rises by about 60 per second at normal speed and faster in turbo. **2)** `READ` of a WRAM address matches the debugger console's examine command. **3)** `KEYS 80` (Start) for a few frames visibly presses Start in a game. **4)** While connected, keyboard, controller, rapid-fire and mouse-control (left click as A) input do nothing, and the title shows " (remote)". **5)** On disconnect, the keyboard works and the title is restored. **6)** Pipelined `WAIT 30` + `FRAME` replies in order, the `FRAME` reply following the `WAIT` reply. | Revert. |
| 3 | Mac | Remote pause and step in `-run`, D10's "not running" rules and single reply owner, and the linked rule (D7, D8, D10, D11). | **1)** While remote-paused, `FRAME` doesn't change over 5 s, and the battery-save timer, menu reset, save state and window resizing all keep working, with no beachball. **2)** `STEP 10` advances exactly 10. **3)** `KEYS 10; STEP 1; KEYS 0; STEP 1` from a pause: the game's joypad read shows A on exactly the first stepped frame, not the second. **4)** A screenshot, a menu pause and resume, and a reset each leave the client connected; a remote pause survives each of them. **5)** During a menu pause or a debugger break, `READ` and a pending `WAIT` reply `ERR not running` within about 100 ms, and replies stay in order. **6)** Connecting a link cable to the holder: `FRAME` reports `stopped` and `READ` replies `ERR not running` until the cable is disconnected, then both work again. **7)** Closing the window, or quitting the app, while remote-paused exits cleanly. **8)** A client disconnecting while remote-paused resumes the game. | Revert. |
| 4 | Mac (RoS-Map lane) | The consumer check: RoS-Map's `tools/game_server.py` drives Metroid II through the port (Downstream commitments). | RoS-Map reads the Metroid count and Samus's position live from the app, moves her with `KEYS`, and pauses and steps while deciding. It posts STATUS:CLEAN on the PR. | — |
| 5 | Mac | Revision 4: watch-only connections (D16–D19). In `GBRemoteControl.m`, the connection's mode is set from its first line, and the keypad, the title and `connectionChanged` follow the `HELLO`, not the accept. `Document.m` gets the " (watched)" title. GBView's guard asks "controlled", not "connected". The checks go in `Misc/remote_control/check_watch.py`. It starts after revision 4's Step 0 (the panel, RoS-Map's consumer review and the operator's go), and lands as follow-up commits on the TAD's PR (#21), as Steps 1–3 did on #14. | Automated, against `joyprobe.gb`: **1)** `HELLO watch` replies `OK sameboy-remote 2 watch`, and plain `HELLO` still replies `OK sameboy-remote 1`. **2)** From a watcher, `KEYS 10`, `PAUSE`, `RESUME` and `STEP 1` each reply `ERR watch only`. `FRAME` keeps rising and the probe's latches show no key. **3)** A second connection of either kind gets `ERR busy` while a watcher is connected. **4)** A later `HELLO` in the other form replies `ERR bad argument`, in both modes. **5)** The Step 2 and Step 3 checks still pass unchanged (a controlling client is as before). **6)** 600 frames of pipelined `WAIT 1` + two `READ`s (the probe's frame counter `C002` and its late latch `C010`–`C011`) at normal speed: no `WAIT` frame number is skipped, and the counter read behind each `WAIT` always agrees with that frame number, at the offset fixed by the first sample, so the two reads came from the same boundary. By hand (operator), with a watcher connected: **7)** the title shows " (watched)", and keyboard, controller, rapid fire and mouse-control A all work. **8)** Holding A, `READ` of the probe's latch shows A on the frames it's held. **9)** Holding a direction while the watcher disconnects, there's no release and no flicker in the probe's latches. | Revert the step's commits; plain `HELLO` behaviour is untouched. |
| 6 | Mac (RoS-Map lane) | The consumer check for revision 4: `tools/brain/record.py` records the operator playing Metroid II through `HELLO watch`. | The operator plays while it records, and their controller works throughout. The recording's frame numbers have no gaps, and its `$FF80` values match the buttons pressed. RoS-Map posts STATUS:CLEAN on #21 before it merges. | — |

## Client review status

- [x] RoS-Map (game server lane): STATUS:CLEAN at `732fcf9` (protocol),
  then at `6989ec0`. The second re-confirmed D7 (bounce emulation off while
  connected, and the known limit) and passed Step 4. It
  confirmed the four revision-3 changes: `HELLO` first (D3), strict
  ordering with `WAIT` blocking (D4), a mask in effect from the next frame
  including a `STEP`'s first (D7), and a linked document reporting
  `stopped` (D10, D11).
- [x] SameBoy lane: implementation-side sign-off. B1, S1 and S2 are
  addressed in revision 2; R1, R2 and C1–C4 are folded into revision 3.
- [x] RoS-Map, revision 4 (D16–D19): STATUS:CLEAN at `f588283`
  (relayed by the operator and posted on #21). It accepted D19's pipelined
  `WAIT 1` + `READ` in place of a `WATCH` subscription, and D17's keypad
  hand-over at `HELLO`. Its one ask, that check 6 prove several `READ`s
  behind one `WAIT` come from the same boundary, is folded into Step 5
  check 6.
- [x] SameBoy lane, revision 4: drafted it from RoS-Map's request,
  delivered through the operator on 2026-12-03 as a file outside the repo.
  The request's substance is in D16's rationale: the agent needs every
  frame's memory while the operator plays, and today any connection takes
  the keypad.

## Downstream commitments

- **RoS-Map:**
  - Builds `tools/game_server.py` with two backends behind one interface:
    its in-process headless core (which keeps cheats, for checks only) and
    this port (no cheats, by D1).
  - Sends `HELLO` first.
  - Handles `ERR not running` by waiting and retrying (D10).
  - Records the protocol version it needs.
  - Revision 4: `tools/brain/record.py` opens with `HELLO watch` and
    refuses a port without it (D19). It keeps its `WAIT 1` + `READ`
    pipeline full and refills it after `ERR not running`. It runs Step 6.
- **Upstream (SameBoy lane):** #17 makes `GB_set_emulate_joypad_bouncing(gb,
  false)` cancel pending bounces, which closes D7's known limit. It's
  review-only against `master` and goes to `LIJI32/SameBoy` once approved.
  After an upstream sync brings it to `develop`, D7's known-limit note can
  be removed.
- **kwigboy (later, through the operator):** this protocol is a candidate
  shape for kwigboy's own "play from outside" interface. That would be a
  separate agreement and a separate TAD, so it doesn't gate this one.

## Progress log

- 2026-12-01: first draft by the RoS-Map agent, handed to the SameBoy lane
  through the operator.
- 2026-12-01: SameBoy lane review, round 1: changes needed.
  - B1: the pause in the vblank callback hangs `performAtomicBlock:` users.
  - S1: the listener was tied to start/stop.
  - S2: local input landed between frame boundaries.
  - Plus corrections to D2, D5, D6, D7 and D9.
- 2026-12-01: revision 2 by the RoS-Map agent. The pause moved into `-run`,
  the listener lives with the document, the remote mask is the only key
  writer, and the "not running" rules and run state were added.
- 2026-12-01: SameBoy lane review, round 2: nearly clean.
  - R1: the mask was applied one frame late in a `STEP`.
  - R2: linking a cable broke the port silently.
  - C1–C4: one reply owner, `WAIT` blocking, `HELLO` first, and step order
    versus canon.

  The operator approved folding these in rather than another round trip.
- 2026-12-01: revision 3 by the SameBoy lane, placed in the fork.
  - R1 → D7, and Step 3 check 3.
  - R2 → D9, D10, D11, and Step 3 check 6.
  - C1 → D10, and the loop sketch.
  - C2 → D4, the `WAIT` row, and Step 2 check 6.
  - C3 → D3, and Step 1.
  - C4 → the new Step 0, replacing the old Step 4.
- 2026-12-01: panel round 1 on PR #14 (4 reviewers): findings, all
  precision fixes and no design changes. D5 now counts all five vblank
  types explicitly, `ARTIFICIAL` included, and cites `display.h` and the
  early return's real lines. D7's description of `GB_set_key_mask` is
  corrected. Argument bases are spelled out: lengths are decimal, so the
  4096 bound reads as intended.
- 2026-12-01: panel round 2: CLEAN by majority (3 of 4). The dissent
  (Codex) was valid and is fixed. Mouse controls press A through
  `GB_set_key_state` (`GBView.m:863`, `872`), outside D7's guarded paths.
  D7 now guards them and names the non-key inputs (the MBC7 tilt sensor)
  as out of scope. Step 2 check 4 now covers mouse input.
- 2026-12-01: panel round 3: CLEAN by majority (3 of 4). The one LOW
  finding (a fourth tilt-sensor call site at `GBView.m:894`, outside the
  cited range) is fixed. The cited range is now 660–894.
- 2026-12-01: RoS-Map consumer review on PR #14: STATUS:CLEAN at
  `732fcf9`. It confirmed all four revision-3 protocol changes and asked
  for no changes. Its note 1, a sentence on read consistency, was added to
  the `READ` row. RoS-Map runs Step 4 once Steps 1–3 land. TAD gates: the
  panel CLEAN (round 3) and the consumer CLEAN; the operator's go is
  pending.
- 2026-12-01: operator go. **Step 1 landed** (`Cocoa/GBRemoteControl.h/.m`,
  plus `Document.m` hooks: create after a successful ROM load, skipping GBS
  files; close first thing in `-close`).
  - Design notes:
    - The listener is a BSD socket on its own thread, with `poll`, a
      100 ms tick (D10) and a self-pipe for prompt wakeups.
    - One `NSCondition` guards the queue, the reply buffer and the remote
      state. It's also D8's condition variable for Step 3.
    - Replies go into a buffer that only the socket thread writes to the
      socket, so the emulation thread never blocks on a slow client. The
      client socket is non-blocking with `SO_NOSIGPIPE`. A client is
      dropped above 1 MiB of unread replies or a 256-byte line.
    - No run loop is wired yet, so the loop is never live. The socket
      thread answers everything under D10: `FRAME` reports `stopped`, and
      the frame-dependent commands reply `ERR not running` after argument
      checks.
  - Validation, on the Mac with `make cocoa` (clean build) and the built
    app launched with `-GBRemoteControlPort 8765` (the arguments domain,
    so nothing persisted), using a stdlib client:
    - with the default unset, the connection is refused;
    - the port listens on `127.0.0.1:8765` only (`lsof`);
    - `HELLO` replies `OK sameboy-remote 1`;
    - 16 pipelined commands answer in order with the expected replies and
      errors;
    - a second connection gets `ERR busy` and the first is still served;
    - `BYE` replies `OK` and closes;
    - `POST / HTTP/1.1…KEYS 80` is closed with no reply;
    - reconnecting after a disconnect works.

    All pass.
  - **Still owed for Step 1:** "closing the document frees the port, and
    the next document opened claims it." It needs a window closed by hand.
    Scripting it through System Events timed out on a macOS permission
    prompt. The operator will check it by hand. "No button pressed" for
    the HTTP case can only be observed once Step 2 wires the keys. Step
    2's check 3 covers it.
- 2026-12-01: panel round 1 on the Step 1 code: 1 of 4 CLEAN. Fixed:
  - `_closing` is now a C11 `atomic_bool`, not a `volatile bool`;
  - the rejected socket is made non-blocking before `ERR busy` is written,
    so the socket thread never blocks on a client;
  - `READ_DIRECT` is commented to say only the syntax is checked so far,
    and Step 2 must bound `offset + length` against
    `GB_get_direct_access`'s size before reading.

  Rebuilt; the Step 1 checks pass again.
- 2026-12-01: **Step 1 complete.** The operator ran the check that was
  owed, by hand, on the app built from `836279d` (`next` with #16's
  launch-defaults fix merged in from `develop`):
  1. Launch with `-GBRemoteControlPort 8765` and a ROM.
  2. ⌘W.
  3. File → Open a second ROM.
  4. Close it, then open another.

  With no document open, nothing listened on 8765 (`lsof`). With the
  reopened document, `127.0.0.1:8765` was listening and answered `HELLO` /
  `FRAME` / `BYE` with `OK sameboy-remote 1` / `OK 0 stopped` / `OK`. The
  port follows the open document per D9.
- 2026-12-01: **Step 2 landed** (frame boundary, `READ`, `READ_DIRECT`,
  `KEYS`, `WAIT`, the input guard, the title).
  - `-[Document run]`'s single-core branch calls `runLoopStarted:`, then
    `frameBoundary:` after every `GB_run`/rewind, then `runLoopStopped`.
    `vblankWithType:` calls `vblank` before its `SKIPPED_FRAME` return.
  - `WAIT` blocks the queue until it completes (D4). A pending `WAIT`
    replies `ERR not running` when the loop exits.
  - The mask is applied with `GB_set_key_mask` at every drain while a
    client is connected (D7). A disconnect clears it at the next drain.
  - `READ_DIRECT` is bounded by `GB_get_direct_access`'s real size.
  - GBView's game-input paths are guarded on `remoteControlConnected`, a
    lock-free atomic:
    - keyboard keys and rapid fire;
    - controller buttons and rapid fire;
    - the `-flip` rapid-fire loop;
    - mouse-control A;
    - one more than D7 lists, the controller's faux-analog d-pad
      (`GB_set_faux_analog_inputs` in `movedAxes2D:`).

    The remote also turns `use_faux_analog` off for player 0 while it
    holds the keypad.
  - The title shows " (remote)" via a `displayName` override, refreshed on
    connect and disconnect.
  - `_remoteControl` is now cleared only after `-stop` in `-close`, so the
    emulation thread never sees it change.
  - Not yet in this step: `PAUSE` sets the flag and `FRAME` reports
    `paused`, but the loop doesn't stop until Step 3. `STEP` replies
    `ERR not running` until then.
  - Validation: `make cocoa` builds clean. The app was launched with
    `-GBRemoteControlPort 8766` and `joyprobe.gb`, a test ROM that
    latches both joypad nibbles into `C000`/`C001` each frame. A stdlib
    client checked these, all passing:
    - `FRAME` reads `running` and rises 60.0/s;
    - `READ C000 16` equals `READ_DIRECT wram 0 16`, and `READ FF80 127`
      equals `READ_DIRECT hram 0 127`;
    - `READ_DIRECT` rejects `hram 7F 1`, `hram 7E 2`, `oam 0 161` and
      `cart_ram` on a cartridge without RAM, and accepts `oam 0 160`;
    - `READ 0134 8` returns the header title;
    - `KEYS` 0/80/10/01/F0/05 read back as nothing/Start/A/Right/all four
      buttons/Right+Up;
    - `KEYS FF` reads back as Right+Up plus all buttons, the core's
      opposing-direction rule;
    - `WAIT 30` + `FRAME` reply in order, 30–31 frames after the prior
      `FRAME` (the `WAIT` starts at the next boundary);
    - after `BYE` with Start held, followed by an HTTP `POST … KEYS 80`, a
      new client reads Start released.
  - **Still owed (operator, by hand):** while a client is connected, the
    keyboard, controller and mouse do nothing and the title shows
    " (remote)"; after disconnect both come back. `FRAME` rises faster in
    turbo.
- 2026-12-01: panel round 1 on the Step 2 code: 1 of 4 CLEAN. All four
  findings fixed:
  - **(1) Rapid fire:** the controller guard skipped rapid-fire button
    releases, leaving rapid fire stuck on after a disconnect. Releases now
    still clear `_rapidA`/`_rapidB`.
  - **(2) `WAIT` latency:** a `WAIT` completing with nothing queued behind
    it didn't wake the socket thread, so its reply waited for the 100 ms
    poll tick. That capped a lock-step agent at about 10 `WAIT`s a second.
    It now wakes immediately. A new check: 20 lock-step `WAIT 1`s advance
    42 frames (about 2 per round trip), where the bug would give 120 or
    more. It's measured in frames because the host was heavily loaded
    (load average about 360) and wall-clock rates varied between 48 and
    60 fps.
  - **(3) SGB multiplayer:** GBView blocks local input for every player,
    so while connected the remote now holds players 1–3 released
    (`GB_set_key_mask_for_player(…, 0, player)`), not just player 0.
  - **(4) `malloc`:** `hex_reply` checks its `malloc` result.

  Rebuilt; the 21 Step 2 checks pass.
- 2026-12-01: panel round 2 on the Step 2 code: CLEAN by majority (3 of
  4).
  - **Codex's dissent, valid, fixed:** the socket thread closed the wake
    pipe on exit. The emulation thread can still call `-wake` after
    `-close`, until `-[Document stop]` returns, so it could write to a
    closed and possibly reused descriptor. The pipe is now closed only in
    `dealloc`. The run loop holds a strong reference while it can call
    `-wake`, so no writer remains by then. The fds start at -1, so a
    failed `init` closes nothing.

    Rebuilt; the 21 Step 2 checks pass.
  - **Operator, by hand:** with `remote_hold.py` connected, the title
    showed " (remote)". The keyboard, controller and mouse check, and
    turbo raising `FRAME`'s rate, are still owed. The host is loaded by a
    kwigboy `make check`, so turbo is best checked after that.
- 2026-12-01: **Step 2 complete.** The operator ran the remaining checks
  by hand after kwigboy's `make check` freed the host, using
  `remote_hold.py` connected with the SameBoy window in front:
  - arrow keys, X, Z, Return, controller buttons and a mouse click did
    nothing to the game;
  - holding turbo (space) raised `FRAME`'s per-second count well above
    60;
  - after `BYE`, local input worked again and " (remote)" left the title.
- 2026-12-01: **Step 3 landed** (remote pause and step, the debugger-stop
  rule).
  - `-[GBRemoteControl waitIfPaused:]` runs before every `GB_run`. It's a
    lock-free atomic check (`_holdLoop`, which mirrors "paused and no
    `STEP` frames left"), because `GB_run` runs once per instruction.
    While paused, it does a 10 ms timed wait on the queue's
    `NSCondition`, drains the queue (applying the mask), and the loop
    services `_pendingAtomicBlock` and re-checks `_running` (D8).
  - `STEP n` shares `WAIT`'s countdown and blocks the queue the same way.
    After it, the loop holds again.
  - The socket thread treats `GB_debugger_is_stopped` as not running. It
    fails a pending `WAIT`/`STEP` and answers the queue (D10). `FRAME`
    reports `stopped` whenever the socket thread answers.
  - Linked documents need no extra code: linking stops the document and
    restarts it in `-run`'s two-core branch, which never marks the loop
    live, and a slave's own `-run` never runs.
  - Validation: a stdlib client against `joyprobe.gb`, which now also
    latches the joypad at LY 100 into `C010`/`C011`. All pass:
    - `PAUSE` holds `FRAME` and the game's own counter (`C002`) still
      for 3 s;
    - `WAIT` while paused gives `ERR paused`;
    - `STEP 10` and `STEP 60` advance `FRAME` and `C002` by exactly 10
      and 60;
    - `KEYS 10; STEP 1` shows A in the first stepped frame at the late
      latch, and `KEYS 0; STEP 1` shows it released in the next;
    - `STEP` while running gives `ERR not paused`;
    - `RESUME` runs freely;
    - an abrupt disconnect while paused resumes the game.

    The Step 2 checks still pass.
  - **Finding, an open decision:** the early latch, read a few dozen
    cycles after vblank, sees the *previous* mask on the first stepped
    frame. That isn't mask timing. It's the core's switch-bounce
    emulation (`Core/joypad.c`, `should_bounce` / `get_input`): a changed
    key flickers for about 0xFFF cycles, and Cocoa leaves bounce emulation
    on. Games that read the joypad in their vblank handler, Metroid II
    included, read inside that window. So the agent's first frame of a
    press or release can be lost or flicker. **Option:** turn bounce
    emulation off (`GB_set_emulate_joypad_bouncing`) while a client holds
    the keypad, and back on when it leaves. That changes what the
    protocol promises (D7) and needs the operator's call, and RoS-Map's.
- 2026-12-01: panel on the Step 3 code: CLEAN by majority (3 of 4).
  Codex's dissent was valid and is fixed: while connected, the remote now
  also turns faux-analog input off for SGB players 1–3, not just player 0,
  before holding their keys released. Rebuilt; the Step 3 and Step 2
  checks pass.
- 2026-12-01: **key bounce resolved** (operator decision: turn it off
  while a client holds the keypad).
  - `applyKeysLocked:` calls `GB_set_emulate_joypad_bouncing(gb, false)`
    before applying the mask. The release path turns it back on, which is
    Cocoa's only setting, since Cocoa never changes it. D7 is amended to
    say so.
  - Validation: `joyprobe`'s early latch, a few dozen cycles after vblank
    and previously stale and semi-random, saw a `KEYS 10; STEP 1` press
    and a `KEYS 0; STEP 1` release on the first stepped frame 10 times out
    of 10. All 14 Step 3 checks and 21 Step 2 checks pass.
  - RoS-Map is asked to re-confirm D7 on PR #14.
- 2026-12-01: **Step 3 checks, by hand (operator)**, with
  `remote_pause.py` holding the game remote-paused. All of these passed:
  - menus, window resizing and save state worked with no beachball;
  - a screenshot, Emulation → Pause then resume, and Reset each left the
    client connected and still `paused`;
  - closing the window, and quitting the app, while remote-paused exited
    cleanly.

  **Still owed:** the debugger-break and link-cable `stopped` checks
  (Step 3 checks 5 and 6).
- 2026-12-01: **Step 3 complete.** The operator ran the two remaining
  checks by hand with `remote_hold.py` connected:
  - **Debugger:** Break Debugger turned `FRAME` from `running` to
    `stopped`, and `continue` brought it back to `running`.
  - **Link cable:** connecting the holder to a second open game showed
    `stopped`, and Connect → None brought back `running`.

  All of Steps 1–3's checks, automated and by hand, now pass. Step 4,
  RoS-Map's consumer check, is next.
- 2026-12-01: final panel round on PR #14 at `0baee19`: CLEAN by majority
  (3 of 4).
  - **Codex's dissent, valid:** disabling bounce emulation doesn't cancel
    a bounce already in progress, so a local key changed within about
    0.5 ms before the remote takes over could flicker on the first remote
    frame.
  - **Operator decision:** document it as a known limit in D7 rather than
    change `Core/` in this PR.
  - **The core fix** is staged as review-only PR #17 (branch
    `feature/core-bounce-cancel` from `master`). A headless harness on
    `joyprobe.gb` showed it: disabling bouncing right after a press read A
    correctly in the first frame 10 of 20 times before the fix and 20 of
    20 after.
- 2026-12-01: **Step 4 complete. RoS-Map STATUS:CLEAN at `6989ec0`**
  (consumer comment on PR #14).
  - **D7 re-confirmed.** The known limit can't reach the game server: its
    agent never touches local keys, and it sends `HELLO`, `PAUSE` and its
    first `KEYS` well after any.
  - **Step 4.** RoS-Map's `tools/sameboy_remote.py` drove Metroid II in
    the app, built from `6989ec0`. All passed:
    - the header read `METROID2`;
    - `PAUSE` held, and `STEP 10` was exact;
    - it read the bank, the Metroid count, health and Samus's position;
    - Right and Left moved her;
    - A held for 1 and for 4 stepped frames reached the game's own input
      bytes (`$FF80` held, `$FF81` new) on exactly those frames;
    - A held for 4 frames jumped;
    - `READ_DIRECT` `wram` and `cart_ram` both worked;
    - the game ran at 60 frames a second.
  - **Consumer note, not a TAD defect.** The app writes the battery save
    beside the ROM it opens, following symlinks. To drive a read-only dump
    without writing beside it, open it through a `.gbcart` folder whose
    `rom.gbl` points at the dump, so `battery.sav` stays in that folder.
  - All TAD gates are met except the operator's merge go.
- 2026-12-01: lite panel at `fc022e6`: CLEAN by majority (2 of 3).
  Codex's dissent was valid and is fixed before merge. The listening
  socket was blocking, so a connection that vanished between `poll()` and
  `accept()` could block the socket thread, leaving `-close` to time out
  and the port held. The listener is now `O_NONBLOCK`, and `acceptClient`
  already returns on a failed `accept()`. Rebuilt; the 21 Step 2 and 14
  Step 3 checks pass, and a second connection still gets `ERR busy`.
- 2026-12-01: lite panel at `74ae3b7`, after the non-blocking listener
  fix: CLEAN by majority (2 of 3; sonnet and opus-4-7 CLEAN). Codex's
  dissent asked for `fcntl(_listenFD, F_SETFL, O_NONBLOCK)` to be
  error-checked. It wasn't chased before merge, under canon's cutoff
  discipline:
  - `F_SETFL` on a socket this code created moments earlier has no
    realistic failure mode;
  - the same unchecked pattern already covers the client socket and the
    wake pipe;
  - the listener change was itself the previous round's fix.

  If it's ever done, it's a follow-up covering all three call sites. The
  reasoning is also in a comment on #14.
- 2026-12-01: **merged** to `develop` in #14 (`108a84c`), at `74ae3b7`.
  The TAD's work is done. The one open item is D7's known limit. It waits
  on the core change staged in review-only #17 being accepted upstream and
  synced into `develop`.
- 2026-12-02: doc pass after merge.
  - Step 2 promised a stdlib client in the fork; it had been run from a
    scratch folder and never committed. It's now in
    `Misc/remote_control/`:
    - `check_frames_reads_keys.py` (Step 2);
    - `check_pause_step.py` (Step 3);
    - `joyprobe.asm`, the probe ROM;
    - `remote_hold.py` and `remote_pause.py`, the by-hand helpers;
    - a README with build and run instructions.

    Step 2's row points there now.
- 2026-12-03: **revision 4 drafted** by the SameBoy lane from RoS-Map's
  request for a watch-only mode (the operator's go-ahead for the handoff
  was given to RoS-Map the same day). New: D16 (two connection modes), D17
  (the keypad belongs only to a controlling connection, from its `HELLO`),
  D18 (" (watched)") and D19 (versions, and no `WATCH` subscription for
  now), plus Steps 5–6. D19 rests on reading `executeQueueLocked:`: a
  completed `WAIT` lets the commands behind it run at the same boundary,
  so pipelined `WAIT 1` + `READ` pairs see every frame. Step 5 check 6
  measures it.
  Measured the same day against the shipped port (`c045046`, a plain
  `HELLO`, `joyprobe.gb`), keeping 40 pairs of `WAIT 1` + `READ C002 1` in
  flight: 600 samples in 10.1 s, with no gap in the `WAIT` frame numbers
  and none in the probe's own frame counter.
- 2026-12-03: operator decision on D19: no `WATCH` subscription for now,
  since pipelined `WAIT 1` + `READ` covers it. Revision 4 goes to the
  panel on #21.
- 2026-12-03: panel round 1 on #21 at `f588283`: 1 of 4 CLEAN. All
  findings were valid wording fixes, and all are made:
  - D3 now allows `HELLO watch` as the one other first line, as does the
    design surface's opening line (Codex HIGH, sonnet MEDIUM);
  - D16's list of allowed commands says `HELLO watch`;
  - `watch only` is added to the error list;
  - D17's note says precisely what's left behind: the core's last-applied
    mask and bounce emulation off;
  - the review status no longer relies on an out-of-repo file.

  RoS-Map's consumer review at `f588283` (STATUS:CLEAN) is folded in
  too: Step 5 check 6 also proves that the `READ`s behind one `WAIT` come
  from the same boundary, and the "watching every frame" paragraph says
  so. Step 5 lands on #21 itself, per canon's in-repo pattern.
