# TAD — frame recording for the SameBoy app (Cocoa)

**Status:** Steps 0–3 complete (2026-12-11), PR #22; awaiting merge. Gates: the panel, RoS-Map's consumer
review and the operator's go.
**Extends:** [`remote-control.md`](remote-control.md) (D1–D15) and
[`remote-watch-mode.md`](remote-watch-mode.md) (D16–D19). Both have
shipped and are frozen, so this is a new TAD, per canon's post-merge rule.
Decisions carry on their numbering from D20. Earlier decisions this TAD
doesn't amend still hold.
**Requested by:** RoS-Map lane (`kwigbo-org/RoS-Map`), 2026-12-11, through
the operator.
**Implementation host:** the operator's Mac only (`make cocoa`).
**Placement:** `docs/tads/frame-recording.md`. The code is new files
`Cocoa/GBFrameRecorder.h/.m`, plus hooks in `Document.m` and
`GBRemoteControl.m`.
**Drafted by:** the SameBoy lane, 2026-12-11.
**Line references** are to `develop` at `a7ee04e`.

## Problem

RoS-Map's agent is about to start a fresh run of Metroid II through the
port. The operator wants a journal of the run, with short replay clips:
the stretch of play an entry tells, as real game footage. The agent already
logs every frame of its play with the port's frame number. So a clip is
"frames A to B", and what's missing is the picture for those frames.

Two alternatives were considered and rejected:

- **macOS screen capture.**
  - It needs the Screen Recording permission.
  - It captures the scaled window and whatever overlaps it.
  - Its frames don't line up with the emulator's.
- **Reading VRAM over the port.** That gives the wrong picture: the
  background, window and sprites would still need composing, the way the
  PPU does it. It also slows the agent's own per-frame reads.

SameBoy can already record audio (`GB_start_audio_recording`, "Start Audio
Recording…"). This TAD asks for the picture's equivalent, numbered by the
frame counter that `FRAME` and `WAIT` report.

## Decisions

| # | Decision | Rationale |
|---|---|---|
| D20 | **A frame recorder belongs to the document.** It is a new class, `GBFrameRecorder`, with one recording at a time per document. The port (D28) and the menu (D30) are two ways to control the same recorder. A recording outlives clients: it keeps running while clients disconnect and reconnect, and through an operator pause, a reset or a remote pause. It stops on `RECORD STOP`, on the menu item, when the document closes, or on a write error (D25). | The agent's driver reconnects between sessions, and a recording must not break when it does. The operator records their own play with no client connected. The document already owns the port (D9), and the recorder lives beside it. |
| D21 | **A recording holds exactly the frames `FRAME` counts, one record each.** Those are the frame boundaries of `-run`'s single-core loop (D5), at any speed, including a `STEP`'s frames. Nothing is recorded while emulation isn't running, which covers a remote pause, a menu pause, the debugger stopped, and a link cable connected (D10's "not running"). Every vblank type that ends a counted frame gives one record:<br>• `NORMAL_FRAME` and `ARTIFICIAL`: a picture.<br>• `LCD_OFF`: a picture of the blank screen the core draws.<br>• `REPEAT` and `SKIPPED_FRAME`: a record marked "same as the previous frame", with no pixels. The core rendered nothing new for these. A `REPEAT` is a frame the screen keeps, and a turbo frame skipped with `SKIPPED_FRAME` isn't rendered at all (`Core/display.c:198-216`).<br>**The first record always holds a picture.** If the first counted frame drew nothing new, it stores the last picture the core drew, so a kind-1 record always has a picture before it.<br>**Rewind:** a rewind step reloads a saved state without a vblank (`GB_rewind_pop`, `Core/rewind.c:167-199`), so `FRAME` doesn't count it and nothing is recorded for it. Frames that run after a rewind are recorded with the numbers continuing, so the picture jumps back in game time there. | Frame numbers in the file never skip, so "frames A to B" means the same thing in the agent's log and in the recording. Storing nothing for a frame with no new picture is both honest and cheap, and a clip maker repeats the last picture for it. |
| D22 | **Numbering.** While the port is enabled, a record carries the number `FRAME` reports once that frame has ended: the number in the `WAIT 1` reply for it. Without a port, records are numbered from 0 at the start of the recording, and the file header says which scheme applies.<br>**Which frame a picture shows** (RoS-Map's note 1). Record n's picture is what the LCD drew during frame n. A game's response to frame n's keys may show in it, or only in record n+1, depending on when the game reads the joypad and writes the screen. Step 2's check 1 measures this offset on `joyprobe.gb`, whose screen reflects its latched A (below), and writes it here as 0 or 1. **Measured: 0** (2026-12-11, `check_record.py` on `joyprobe.gb`). With A held from stepped frame n (n is `STEP 1`'s reply), record n is the first picture drawn dark. So record n's picture shows the game's response to frame n's keys, for a game that reads the joypad at the start of vblank and draws in the same frame. A game that reads its input later in the frame, or draws a frame behind, will show it in a later record. | The agent's log already uses the port's numbers. A recording made from the menu without a port still needs numbers that are stable within the file. |
| D23 | **The picture is the core's pixel output, before the view scales or filters it, stored as 24-bit RGB.** That is the buffer the core writes through `GB_set_pixels_output`, at its real size: 160 × 144, or 256 × 224 with an SGB border (`GB_get_screen_width`/`height`). It is taken before the view's shaders, scaling and frame blending, and after the core's palette and color correction, which is what the LCD shows. Each record's picture is compressed with zlib (system `libz`, level 6). Not proposed: DMG 2-bit shade indices, which the request listed as ideal. The core outputs only RGB. Mapping it back to shades depends on the palette setting, isn't defined for CGB or SGB colors, and isn't clean for the LCD-off screen. A clip maker that wants four shades can map the four DMG colors itself.<br>**Size, measured** (RoS-Map's note 3): 2.3 KB per picture record on average for Metroid II (median 2.4, max 3.1; 2026-12-11). That's about 140 KB/s, or 0.5 GB an hour, at normal speed. A later format version could add an XOR-against-previous record kind, with a full picture every N records, if that ever matters; version 1 doesn't need it. | It's exactly what the emulator displayed, pixel for pixel, at any model. Game Boy frames compress to a few KB, so a 60 fps recording is a few hundred KB a second. zlib is readable from Python's standard library. |
| D24 | **File format:** `<name>.sbrec`, little-endian, append-only. See "File format" below. Each record is self-contained, with its number, kind, size and payload, so a file can be read while it's still being written, and a cut-off last record is ignored. | One file per recording, streamable, and readable with `struct` and `zlib`. The record size allows for a screen size that changes mid-recording (the SGB border turned on or off). |
| D25 | **Writing happens off the emulation thread.** At each counted frame, the emulation thread copies the frame and queues it: width × height × 4 bytes, so 92 KB for the Game Boy screen and 224 KB with an SGB border. A serial dispatch queue converts it to RGB, compresses it and writes it. If more than 600 frames (about 10 s, at most 55 MB, or 134 MB with an SGB border) are waiting, the recording stops with an error, and `RECORD` status shows it. It doesn't block emulation, and it doesn't drop frames silently. | Compression and disk I/O mustn't slow the agent's frames or its reads (request check 7). At normal speed the queue stays near empty. The cap is only for a disk that can't keep up. |
| D26 | **Paths.** From the port, a name only: 1–64 characters from `A–Z a–z 0–9 . _ -`, not starting with `.` and not containing `..` anywhere. The app appends `.sbrec` (and `.wav`, D27). The file goes in the document's folder: the `.gbcart` folder for a cart folder, otherwise the folder holding the ROM. An existing file is never overwritten; the command replies `ERR exists`. From the menu, a save panel lets the operator choose any path. | Under D1, the port changes nothing but buttons. That covers the filesystem too: a client can't pick a path or escape the folder, because neither `/` nor `..` can appear in a name,, or clobber a battery save or an earlier recording. |
| D27 | **Audio is opt-in, and the recorder writes its own WAV.** `RECORD START <name> audio` also records the sound, to `<name>.wav` (16-bit stereo PCM, at the rate `GB_get_sample_rate` gives when the recording starts), from the same frame boundary. The samples come from Cocoa's sample callback (`audioCallback`, `Document.m:205`), which gets every sample the core generates: the APU's (`Core/apu.c:446`) and the SGB intro's (`Core/sgb.c:882-938`), which never reach the core's own WAV recording. The recorder takes each sample on entry to `gotNewSample:` (`Document.m:433`), before the app's volume and its playback buffer. So the recording is at full level, and isn't affected by muted, paused or dropped playback. The emulation thread collects each frame's samples alongside its picture, and the writer queue (D25) appends them to the WAV, then fixes the header's sizes when the recording stops.<br>**Every record carries the number of samples written so far.** That's the count the writer actually appended, so a frame's audio is exactly the samples between the previous record's count and its own. The field is 0 in a recording without audio. A failed WAV write stops the recording with an error, like a failed frame write (D25). If the sample rate changes mid-recording, the recording stops with `sample rate changed`. A WAV's sizes are 32-bit, so a recording with audio stops with `audio limit` before its WAV reaches 4 GiB, which is about 3.1 hours at 96 kHz. A client that wants a longer session starts another recording.<br>The core's audio recording isn't used, so the recorder and the menu's "Start Audio Recording…" don't interfere, and both can run at once. | One count, owned by the writer, is exact by construction. It holds whatever the frame lengths (LCD off), the clock (SGB runs faster than DMG), the emulation-speed setting, or the sound the core sends past its own recorder. It needs no change to `Core/` (D31). |
| D28 | **Port commands: `RECORD`, `RECORD START <name> [audio]` and `RECORD STOP`.** They're allowed from a controlling client and from a watcher; D16's watch-only list is amended to add them. They read the game and change none of its state. **D10's always-answerable list is amended** to add them, so they answer the same way whether emulation is running or not. A `START` while emulation is stopped arms the recording, which begins at the next counted frame. `RECORD` alone replies with the status. | RoS-Map's driver starts a recording when a session starts. A watcher may record the operator's play. A client can tell an older port by its `ERR unknown command` reply to `RECORD`, so the `HELLO` versions stay as D19 left them. RoS-Map's controller compares the plain reply exactly. |
| D29 | **Replies.**<br>• `RECORD` → `OK idle`, `OK recording <file> <first-frame> <records>`, or `OK stopped <file> <reason>` (after an error stop, until the next `START`).<br>• `RECORD START <name> [audio]` → `OK <file> <first-frame>`, where first-frame is the number the first record will carry. Errors: `bad argument` (the name), `exists`, `busy` (already recording), `write <strerror>`.<br>• `RECORD STOP` → `OK <records>`, or `ERR not recording`. If the files can't be finished (the final flush, the WAV header or a close failed), it replies `ERR write <strerror>`, and the status shows `stopped`. | One command answers "is it on, where, and since when". A client learns the first frame number before any record exists. |
| D30 | **Indicator and menu.** The title gets " (recording)" while a recording runs, after any " (remote)" or " (watched)" (D12, D18). A menu item, "Start Frame Recording…" / "Stop Frame Recording", sits beside "Start Audio Recording…" (`MainMenu.xib:424`). It opens a save panel, and its recording has no audio; the audio item stays separate. | The operator can see a recording is on, and can record their own play with no client connected. |
| D31 | **No change to `Core/`**, so the SPM package and the iOS build aren't touched. The Cocoa link line gains `-lz`. | The core's existing pixel output, vblank types and sample callback are enough. |

## File format

All integers are little-endian.

**Header**, 32 bytes:

| Offset | Size | Field |
|---|---|---|
| 0 | 8 | magic `SBFRAMES` |
| 8 | 4 | format version, `1` |
| 12 | 4 | flags: bit 0, numbered by the port (D22); bit 1, audio recorded beside it (D27) |
| 16 | 8 | first frame number |
| 24 | 4 | pixel format: `1` = RGB888, rows top to bottom |
| 28 | 4 | reserved, 0 |

**Each record:** a 28-byte head, then its payload.

| Offset | Size | Field |
|---|---|---|
| 0 | 8 | frame number |
| 8 | 8 | audio samples the recorder has written to the WAV since the recording started, at the end of this frame; 0 without audio (D27) |
| 16 | 1 | kind: `0` picture, `1` same as the previous frame (D21) |
| 17 | 1 | flags: bit 0, reserved (0); bit 1, the LCD was off |
| 18 | 2 | width (0 for kind 1) |
| 20 | 2 | height (0 for kind 1) |
| 22 | 2 | reserved, 0 |
| 24 | 4 | payload length: 0 for kind 1, otherwise the zlib stream of width × height × 3 bytes |

A small reader, `Misc/remote_control/read_sbrec.py` (standard library
only), lists the records and writes any frame as a PNG. It is the
reference for the format, and the checks use it.

## Steps

| # | Host | Action | Validate | Rollback |
|---|---|---|---|---|
| 0 | Mac | This TAD, in a PR from `next` to `develop`. Steps 1–2 land as follow-up commits on the same PR (canon's in-repo pattern). | The panel returns STATUS:CLEAN. RoS-Map posts STATUS:CLEAN as consumer. The operator says go. | Close the PR. |
| 1 | Mac | The recorder, the file format, the menu item and the title (D20–D26, D30, D31), plus `read_sbrec.py`. | `make cocoa` builds clean. On `joyprobe.gb`, recording from the menu for about 10 s and stopping gives a file whose records are numbered consecutively from 0 with no gap, all kind 0 and 160 × 144. A recorded frame decoded to PNG matches, pixel for pixel, the app's own screenshot of the same frame taken while remote-paused. Turbo gives kind-1 records with no gap in the numbers. The title shows " (recording)". The operator records a minute of a scrolling game (Metroid II) from the menu, and the average KB per record goes into D23. | Revert the step's commits. |
| 2 | Mac | The port commands and audio (D27–D29). The checks go in `Misc/remote_control/check_record.py`. | Automated, against `joyprobe.gb`, from the request's checks:<br>**1)** `RECORD START`, 600 frames, then `RECORD STOP` gives 600 records numbered consecutively, matching `FRAME` before and after, and matching `joyprobe`'s own frame counter as read at the same boundaries. **Picture timing:** `joyprobe.asm` gains a visible indicator, setting `BGP` from its latched A each frame so the screen darkens while A is held. From a pause, send `KEYS 10; STEP 1`. Call n the number in `STEP 1`'s reply: the stepped frame, the first that ran with A held. The first record whose picture is dark then gives the offset, n → 0 or n+1 → 1, which goes into D22.<br>**2)** Pixels: covered in Step 1.<br>**3)** A client disconnecting and reconnecting mid-recording leaves the numbers unbroken.<br>**4)** A remote `PAUSE` adds no records, and `STEP 5` adds exactly 5.<br>**5)** Recording works from a `HELLO watch` client.<br>**6)** Names with `/`, `..`, a leading `.` or a disallowed character get `ERR bad argument`, and an existing name gets `ERR exists`.<br>**7)** While recording, 600 frames skip none, in two shapes: a watcher's pipelined `WAIT 1` + `READ`s (the watch-mode TAD's check 6), and RoS-Map's controller shape, which is `KEYS` + `WAIT 1` + several `READ`s per frame with three groups in flight.<br>Also: with `audio`, the WAV holds exactly the last record's sample count, and a `RECORD START … audio` while the menu's audio recording runs leaves both recording.<br>By hand (operator), with a watcher recording: their input stays live (request check 5), and the title shows " (watched) (recording)". | Revert the step's commits. |
| 3 | Mac (RoS-Map lane) | The consumer check. `act.py --serve` records a session, and RoS-Map's clip tool cuts frames A to B into an MP4, with its audio. | The clip's frames line up with the agent's frame log: a known death or kill lands on the frame the log names. RoS-Map posts STATUS:CLEAN on the PR. | — |

## Client review status

- [x] RoS-Map lane: STATUS:CLEAN at `58835cb`, re-confirmed at `205b31f`
  (relayed on #22). It accepted:
  - RGB (D23) and kind-1 records (D21);
  - the recorder's own WAV, counted by its writer (D27);
  - the first record always being a picture, and rewind not being
    recorded (D21);
  - names (D26) and the D10 amendment (D28).

  Its request's "`WATCH` stream" meant the pipelined form D19 shipped.
  Its four notes are folded in:
  - the picture-timing offset, measured in Step 2 check 1 and written into
    D22;
  - check 7 in its controller's shape;
  - the measured size in D23, from Step 1;
  - this label.
- [x] SameBoy lane: drafted this TAD from RoS-Map's request.

## Downstream commitments

- **RoS-Map:**
  - The driver sends `RECORD` first, then `RECORD START <name> audio` only
    on `OK idle` or `OK stopped …`, so a reconnect joins the running
    recording. It treats `ERR unknown command` as an older port and plays
    on without recording.
  - It moves its `.gbcart` folder out of the scratchpad to a durable
    folder before a run.
  - The clip tool reads `.sbrec` per the format above, repeats the last
    picture for kind-1 records, and cuts the WAV by the records' sample
    counts (D27).
  - Recordings stay outside both repos.
  - It runs Step 3.

## Progress log

- 2026-12-11: drafted by the SameBoy lane from RoS-Map's request,
  delivered through the operator.
- 2026-12-11: panel round 1 on #22: 0 of 4 CLEAN. All the findings are
  valid and fixed:
  - **Codex HIGH:** a rewind step raises no vblank, so it isn't counted or
    recorded (D21). The rewind flag is gone.
  - **Codex MEDIUM:** the first record always holds a picture (D21).
  - **Codex MEDIUM:** `..` is forbidden anywhere in a name (D26).
  - **Sonnet MEDIUM:** a fixed 8,388,608 divisor is wrong for SGB, and for
    a changed emulation speed. Records now carry the count of audio samples
    written, counted in the sample callback (D27).
  - **Sonnet LOW:** D10's always-answerable list is amended explicitly
    (D28).
  - **Opus-4-7, opus-4-8 and Codex LOW:** the frame-copy and backlog sizes
    are given for the SGB border too (D25).
- 2026-12-11: panel round 2 at `58835cb`: CLEAN by majority (3 of 4).
  - **Codex's dissent, valid:** the sample callback also carries the SGB
    intro's sound (`Core/sgb.c`), which never reaches the core's WAV, and
    it counts samples whose write failed. So counted samples could drift
    from the file.
  - **Fixed in D27:** the recorder writes its own WAV from the callback's
    samples, so the count is the writer's own. That also removes the
    clash with the menu's audio recording (`ERR audio busy` is gone).
    There's still no change to `Core/`.
- 2026-12-11: panel round 3 at `dfa4e7d`: CLEAN by majority (3 of 4).
  Codex's LOW was a valid wording fix, and it's made: D27 now says the
  callback carries every sample the core generates, not every sample the
  player hears, and the recorder takes samples before the app's volume
  and playback buffer.
- 2026-12-11: lite panel at `205b31f`: CLEAN (3 of 3).
- 2026-12-11: RoS-Map consumer review: STATUS:CLEAN at `58835cb`,
  re-confirmed at `205b31f`. Its four non-blocking notes are folded into
  D22, D23, Steps 1–2 and the review status, and its reconnect rule into
  Downstream commitments.
- 2026-12-11: lite panel at `58eb1f3`: CLEAN by majority (2 of 3). Codex's
  dissent was valid and is fixed: Step 2's picture-timing check now
  defines n as the number in `STEP 1`'s reply. A pause at frame n makes
  the stepped frame n+1, so the old wording was off by one.
- 2026-12-11: lite panel at `76b71a0`: CLEAN (3 of 3). RoS-Map consumer
  CLEAN. Operator go.
- 2026-12-11: **Steps 1 and 2 landed together.** The menu start can't be
  scripted on this host (System Events needs a permission prompt), so the
  port commands came first, and the automated checks exercise the
  recorder through them.
  - `Cocoa/GBFrameRecorder.h/.m`, the recorder:
    - a pthread mutex for start and stop against commits;
    - a serial writer queue that converts, compresses with zlib and
      writes, capped at 600 queued frames;
    - its own WAV, with the header's sizes fixed on close;
    - a 64-bit count of samples written in each record.
  - `Document.m`:
    - the recorder is created with the document;
    - the vblank capture happens before the flip;
    - the single-core loop commits the frame **before** the remote's
      `frameBoundary:`, numbered `frameCount + 1`. This was found in
      testing: committing after it lost the last frame whenever a
      `RECORD STOP` was queued behind a `WAIT` or `STEP` ending on that
      frame.
    - the `RECORD` handler, with the name rules;
    - the menu item, whose save panel starts the recorder via
      `performAtomicBlock:`;
    - the " (recording)" title;
    - samples are taken on entry to `gotNewSample:`.
  - `GBRemoteControl`: `RECORD` is answered through a `recordCommand`
    block, for both connection modes, before the watch-only check.
    `frameCount` is new.
  - `Makefile`: `-lz`.
  - `MainMenu.xib`: "Start Frame Recording…".
  - `Misc/remote_control/`:
    - `read_sbrec.py` and `check_record.py` are new;
    - `joyprobe.asm` draws black while A is latched.
  - Validation: `make cocoa` builds clean. On `joyprobe.gb`, port 8769:
    - **`check_record.py`: 26 of 26 pass.**
      - 600 frames give 600 consecutive records matching `START`'s first
        frame and the `WAIT` reply.
      - The picture offset is 0.
      - `PAUSE` for 1 s, then `STEP 5`, gives exactly 5 records.
      - All seven bad names are refused, and an existing name gives
        `ERR exists`.
      - Numbers stay unbroken across a reconnect.
      - The WAV holds exactly the last record's sample count, 1607–1608
        samples per record at 96 kHz (expected 1607.3).
      - No frame is skipped in RoS-Map's controller shape or the
        watcher's shape while recording.
      - A watcher can record.
    - `check_watch.py` 17/17, `check_frames_reads_keys.py` 21/21 and
      `check_pause_step.py` 14/14 still pass.
  - **Still owed (operator, by hand):**
    - Step 1: the menu item records about 10 s and stops, the title shows
      " (recording)", turbo gives kind-1 records with no gap, and a
      recorded frame matches the app's own screenshot pixel for pixel.
    - D23's size: a minute of Metroid II recorded from the menu.
    - Step 2: a watcher recording while the operator plays, with their
      input live and the title " (watched) (recording)".
- 2026-12-11: panel on the Steps 1–2 code at `0730033`: 2 of 4 CLEAN. All
  four findings are valid and fixed:
  - **Opus-4-8 LOW:** during linked play, audio samples were buffered
    with no frame to drain them. Samples are now buffered only while the
    single-core loop runs (`loopStopped`).
  - **Codex MEDIUM:** closing ignored `fclose`, `fseek` and the WAV
    header's write. These are checked now, and a failure makes
    `RECORD STOP` reply `ERR write …` (D29).
  - **Codex MEDIUM:** a WAV's 32-bit sizes would wrap after about 3.1
    hours at 96 kHz. The recording now stops with `audio limit` first
    (D27).
  - **Codex MEDIUM:** a failed header write left the new files behind,
    so a retry got `ERR exists`. They're deleted now.

  Rebuilt. `check_record.py` 26/26, `check_watch.py` 17/17, and the Step 2
  and Step 3 suites pass.
- 2026-12-11: operator, by hand, Step 1:
  - A joyprobe recording from the menu (`test-record.sbrec`): 3,181
    records, no gaps, first record a picture. Turbo showed as one picture
    then five kind-1 records, repeating.
  - **D23's size, measured:** a minute of Metroid II recorded from the
    menu gave 3,615 records with no gaps. Picture records average 2.3 KB
    (median 2.4, max 3.1), so a normal-speed recording, all pictures, is
    about 140 KB/s, or 0.5 GB an hour. Version 1 needs no XOR record kind.
- 2026-12-11: panel at `910f92b`: CLEAN by majority (3 of 4). Codex's LOW
  was valid and is fixed: if `fdopen` fails after `open` creates a file,
  the empty file is deleted, so a retry isn't refused as `exists`.
- 2026-12-11: **Steps 1 and 2 complete.** The operator ran the remaining
  checks by hand, in Metroid II.
  - **Title:** it showed " (recording)" while recording.
  - **Pixels:** during a remote pause, two screenshots taken 30 s apart
    were byte-for-byte identical to the recording's last record (frame
    377256, the paused frame). That recording held 8,178 consecutive
    records.
  - **A watcher recording while the operator played:** `HELLO watch` +
    `RECORD START` for 60 s gave 3,595 records (382003–385597), all
    pictures, with no gaps, at 1.95 KB per record. The operator's
    controls worked, and the title showed " (watched) (recording)". The
    file went beside the ROM (D26).

  Step 3, RoS-Map's clip check, is next.
- 2026-12-11: **Step 3 complete. RoS-Map STATUS:CLEAN at `c0da50b`**
  (consumer comment on #22).
  - `act.py --serve` recorded about 5.5 minutes of a new game of Metroid
    II with audio: 19,939 records (frames 3062–23000), no gaps, 2.24 KB
    per record.
  - Two hits in the frame log land in the footage at +1 and +3 frames.
    That's Metroid II drawing its energy readout behind its memory, and it
    agrees with D22's offset of 0 for the recording itself.
  - An 8 s clip (frames 15720–16196, 4×, H.264 + AAC), cut by the
    records' sample counts, had picture and sound the same length
    (7.986 s).
