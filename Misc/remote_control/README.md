# Remote-control port: test tooling

Tools for the Cocoa app's remote-control port. The protocol and its
decisions are in [`docs/tads/remote-control.md`](../../docs/tads/remote-control.md),
watch-only connections in
[`docs/tads/remote-watch-mode.md`](../../docs/tads/remote-watch-mode.md), and
frame recording in
[`docs/tads/frame-recording.md`](../../docs/tads/frame-recording.md).
All of these use only the Python standard library.

## The probe ROM

`joyprobe.asm` is a tiny DMG test ROM. Every frame it:

- latches the joypad just after vblank: the d-pad nibble at `C000`, the
  button nibble at `C001` (a 0 bit means pressed);
- counts frames at `C002`;
- latches the joypad again late in the frame, at LY 100: `C010` and `C011`;
- draws the whole screen black while it has A latched, and white otherwise,
  so a frame recording shows which frame first reacted to a key.

The checks use it to see the remote's `KEYS` from inside a game, frame by
frame. Build it with RGBDS (1.0 or later):

```sh
rgbasm -o joyprobe.o joyprobe.asm
rgblink -o joyprobe.gb joyprobe.o
rgbfix -v -p 0 -t JOYPROBE joyprobe.gb
```

## Automated checks

First launch the app on the probe ROM, with the port on. The launch argument
sets the port for that launch only and isn't saved:

```sh
build/bin/SameBoy.app/Contents/MacOS/SameBoy joyprobe.gb -GBRemoteControlPort 8766
```

Then run either check:

| Script | Covers | Exit status |
|---|---|---|
| `check_frames_reads_keys.py <port>` | TAD Step 2: `FRAME` rate, `READ` against `READ_DIRECT`, region bounds, `KEYS` as the game sees them, `WAIT` ordering and latency, `BYE` releasing keys, HTTP requests ignored | 0 when every check passes |
| `check_watch.py <port>` | Watch-mode TAD Step 1: both greetings, a watcher's refused commands, `ERR busy` for either kind, the fixed mode, 600 pipelined frames with no gap and two `READ`s from the same boundary, a controller's release surviving a watcher connecting at once | 0 when every check passes |
| `check_record.py <port> <folder>` | Frame-recording TAD Step 2. `<folder>` is the folder holding `joyprobe.gb`, where recordings are written. Covers: numbering against `FRAME` over 600 frames, the picture-timing offset (D22), `PAUSE` and `STEP 5`, names and errors, a reconnect mid-recording, audio sample counts, a watcher recording, and no skipped frame in either client shape while recording. Each run leaves its `check-<time>-<n>` recordings behind. | 0 when every check passes |
| `check_pause_step.py <port>` | TAD Step 3: `PAUSE` holding the game, exact `STEP n`, `KEYS` landing on a `STEP`'s first frame (including the vblank-time read), disconnecting while paused resumes the game | 0 when every check passes |

Two notes on these checks:

- **Opposing directions.** The core refuses opposing directions
  (`Core/joypad.c`), so `KEYS FF` reads back as Right+Up plus all four
  buttons. The checks expect that.
- **Frame rate.** Under heavy host load, the 60 fps rate can dip. That
  check prints `WARN` and doesn't fail the run. The `WAIT` checks count
  frames instead, so they don't depend on load.

## Reading a recording

`read_sbrec.py <file.sbrec>` is the reference reader for the `.sbrec` format.
It prints a summary and checks that the numbers don't skip. `--list` prints one
line per record, and `--png <frame> <out.png>` writes a frame's picture.

## By-hand helpers

These need you at the app, so there's no pass/fail. `remote_hold.py` and
`remote_pause.py` connect as a controlling client:

| Script | Use |
|---|---|
| `remote_hold.py [port] [seconds]` | Holds a client connected and prints `FRAME` once a second. Use it to check that the title shows " (remote)", that local input does nothing, and that turbo raises the frame rate. Also use it for the debugger and link-cable `stopped` checks: those need the game running, not remote-paused. |
| `remote_watch.py [port] [rounds] [--reconnect]` | Connects watch-only (`HELLO watch`) and prints the keys `joyprobe.gb` saw, 30 frames a round. Use it for the watch-mode by-hand checks: the title shows " (watched)" and your input still works; held A shows on every line; with `--reconnect`, a held direction survives the watcher dropping and reconnecting each round. |
| `remote_pause.py [port] [seconds]` | Remote-pauses the game and prints `FRAME` and a `READ` twice a second. Use it to check that menus and save states still work, that a screenshot, menu pause or Reset keeps the client connected, and that closing or quitting while paused exits cleanly. |
