# TAD — per-frame pictures and a `poke` script verb for `sameboy_tester`

**Status:** shipped (#32, `develop` at `16dcfc2`, 2026-12-21); frozen. Steps 0–3 done.
**Requested by:** GB-SDK (its D-6), 2026-12-19, through `../handoffs/SameBoy/`, for its album section art tests (`docs/tads/ALBUM_SECTION_ART_TAD.md` in GB-SDK, Step 1). SameBoy's D-10.
**Extends:** the tester's fork extensions (`--watch`, `--script`, `--trace-out`, and `--profile` from [`../../Tester/TAD.md`](../../Tester/TAD.md), which has shipped and is frozen). So this is a new TAD.
**Implementation host:** the operator's Mac (`make tester`).
**Placement:** `docs/tads/tester-frame-screenshots.md`, since `Tester/TAD.md` is taken by the profiling TAD. The code is in `Tester/main.c`, with checks in a new `Misc/tester/`.
**Line references** are to `develop` at `3da6afe`.

## Problem

GB-SDK is building album art that fades through white between song parts, while a playback bar along the bottom keeps its full palette. The bar is held by a mid-frame palette write in a STAT interrupt at line 135. The bugs it guards against show only on screen, and only on some frames: a flicker every other frame, a seam at line 96, the bar dimming for one frame. So GB-SDK's tests need a picture of every frame of a transition, 40–80 frames in a row, compared pixel for pixel with a reference.

Today `sameboy_tester` writes one picture, of the run's last frame, beside the ROM (`Tester/main.c:639–690`). Its `--script` knows only `press` and `release` (`:141–148`).

**The tester's frame isn't a video frame.** Its counter, `frames`, which `--script` and `--trace-out` use, advances every 139,810 `GB_run` ticks: "intentionally not the actual length of a frame" (`:1198`). A DMG frame is 70,224 T-cycles, which is 140,448 ticks. So about once every 220 tester frames, a tester frame has no vblank in it. A picture per tester frame would repeat one picture there, which looks exactly like the one-frame flicker GB-SDK is testing for.

## Decisions

| # | Decision | Why |
|---|---|---|
| D1 | **Pictures are numbered by video frame:** the number of vblank callbacks since the run started, the first being 0. Every callback counts, whatever its type. | It is what the screen showed, frame by frame. The tester sets `turbo_dont_skip` (`:1188`), so the core never skips a callback (`Core/timing.c:48`, `Core/display.c:203`), and no number is missing. GB-SDK agreed (2026-12-19). |
| D2 | **`--screenshot-frames FIRST-LAST`** writes a picture for each video frame from FIRST to LAST, inclusive. Both are decimal, FIRST ≤ LAST, and at most 3,600 pictures (a minute) per run; anything else is an argument error. | GB-SDK's shape. The cap keeps a typo from writing gigabytes: each picture is about 92 KB. |
| D3 | **Files are `<rom>.<n>.bmp` beside the ROM** (`.tga` with `--tga`), where `<rom>` is the ROM's name without its extension, as for today's picture. They are written by the same code as today's picture, so the format is identical. Today's last-frame picture doesn't change. | One naming rule for the tester, and the format GB-SDK already reads. |
| D4 | **Rendering is on for the range.** The tester runs with rendering off (`disable_rendering`, `:1188`) and turns it on only for the last frame (`:692`). With the flag, it turns rendering on at the vblank before FIRST (or before the run, when FIRST is 0) and off again after LAST, unless the run's own last picture is close (`:691`). **A picture is the frame as the core composed it, line by line,** so a register written mid-frame (`BGP` at a line, `LCDC.4` at `LY` 95) shows from the line it took effect, as on screen. | A frame drawn with rendering off has no pixels. Turning it on only for the range keeps long runs fast. The line-by-line picture is what GB-SDK's tests are for (its review). |
| D5 | **An LCD-off frame is still a picture.** The core pushes such frames as `GB_VBLANK_TYPE_LCD_OFF`, and with rendering on it fills the screen with the LCD-off colour (`Core/display.c:223–248`), which is white on DMG. The tester writes that picture as it is, and D6 marks it. | GB-SDK asked that "LCD off" can't be confused with "missing". A file plus a mark gives both. |
| D6 | **An index, `<rom>.frames.tsv`, beside the pictures:** a header, then one row per picture written, with the columns `video_frame`, `tester_frame`, `type` and `file`. `type` is `normal`, `lcd_off`, `artificial` or `repeat`, from the callback's type. `tester_frame` is the tester's frame counter at that vblank. | The mark for D5, and a check that no picture is missing. A trace row is per tester frame, so it can't carry a per-picture mark. |
| D7 | **The trace gains a `video_frame` column, only with `--screenshot-frames`, as its last column** (after the watches). On each row it is the video frame being drawn when that row is written. Script events for that tester frame apply right after the row is written (`:1199–1200`), so it is also the video frame a press or poke lands in. | GB-SDK's tests want "the 80 pictures after the press" without working out the drift. Opt-in and last, because GB-SDK's harness reads every column after `buttons` as a watch (`Tests/HarnessTests/Harness.swift:108` in GB-SDK, read 2026-12-19; GB-SDK confirms it in its consumer review), and its existing goldens must not change. |
| D8 | **A short run fails.** If the run ends before LAST was written, because `--length` was too short or a crash check ended it early (`:627–636`, `:1205`), the tester prints `screenshot-frames: wrote <n> of <m>` to stderr and exits 1. | A missing picture must never read as a pass. Today the tester exits 0 even after a crash check (`:1235`). |
| D9 | **`--screenshot-frames` is refused with `--jobs` > 1,** in the pre-fork scan, as `--trace-out` and `--profile` are (`:891–898`). | D8's exit status means something only for one process. |
| D10 | **A script verb `poke ADDR VALUE`:** `<frame> poke 0xADDR 0xVV`, both hex with `0x`. It applies at the end of that tester frame, in file order with `press` and `release` (`:226–236`). It writes with `GB_write_memory`, the CPU's view of memory, so a write to an I/O register has the same effect as the game's own. For `TIMA` (`0xFF05`) that means: the counter takes the value, but the divider keeps its phase, so the next tick comes on the divider's existing schedule; and a write in the cycle just after an overflow reload is ignored, as on hardware (`Core/memory.c:1495–1498`). | GB-SDK's request, to place a timer interrupt at a chosen scanline instead of sweeping 160 frames. Where in its divider phase a `poke` lands depends on the tester frame's position against the timer, so a test seeding `TIMA` checks where its interrupt actually fired rather than assuming an exact scanline. No symbol names in v1, because the script is loaded before the symbol file can be relied on; numbers are what GB-SDK asked for. |
| D11 | **Without the new flag or verb, nothing changes:** the trace, the last picture, the log and the exit status stay as they are, byte for byte. | GB-SDK's existing goldens, and its other tests, must stay green. |
| D12 | **`--length` stays in whole seconds.** A test sets it to cover LAST: video frame LAST arrives at about tester frame LAST × 140,448 ÷ 139,810, so `--length` must exceed that ÷ 60. D8 catches a mistake. | It is upstream's flag; nothing GB-SDK asked for needs it changed. |

## Proposed design surface

```
sameboy_tester --dmg --length 4 --script s.txt --trace-out t.tsv \
               --watch 0xC000 --screenshot-frames 100-179 game.gb
```

Writes `game.100.bmp` … `game.179.bmp`, `game.frames.tsv`, `t.tsv` with a last column `video_frame`, and `game.bmp` (the last frame, as today).

`game.frames.tsv`:

```
video_frame	tester_frame	type	file
100	100	normal	game.100.bmp
101	101	lcd_off	game.101.bmp
```

A script line: `120 poke 0xFF05 0xC0`.

## Steps

| # | Owner | Action | Validate | Rollback |
|---|---|---|---|---|
| 0 | SameBoy | This TAD, in a PR from `next` to `develop`. Steps 1–2 land as follow-up commits on the same PR. | The panel returns STATUS:CLEAN. GB-SDK posts STATUS:CLEAN as consumer. The operator says go. | Close the PR. |
| 1 | SameBoy | `--screenshot-frames`, the index, the trace column and the failure exit (D1–D9, D11, D12). Checks in `Misc/tester/check_screenshot_frames.py`, with a small ROM, `Misc/tester/lcdprobe.asm`, that blacks the screen while A is held and turns the LCD off for 10 frames when B is pressed. | Automated: **1)** a 1,000-frame range gives 1,000 pictures and 1,000 index rows, numbered consecutively, none missing. **2)** With A pressed at tester frame T, the first black picture is the `video_frame` of trace row T, or the next. **3)** With B pressed, the index shows a run of about 10 `lcd_off` rows in a row (9–11 allowed: the ROM times the LCD-off spell with a delay loop, not a frame count), and those pictures are all one colour. **4)** A range past `--length`, or with `--jobs 2`, exits 1 with the message, or is refused. **5)** Without the flag, the trace, `.bmp` and `.log` are byte-identical to `develop`'s tester on the same ROM and script. | Revert the step's commits. |
| 2 | SameBoy | The `poke` verb (D10). | Automated, in the same check: **6)** `poke 0xC0F0 0x5A` at frame T shows `0x5A` in a watch on `0xC0F0` from row T+1. **7)** A bad address, value or missing argument is a script error naming the line. **8)** With the timer stopped (`TAC` bit 2 clear, as `lcdprobe` leaves it), a `poke` to `0xFF05` at frame T shows exactly the written value in a watch on `0xFF05` at row T+1. (A running timer's exact phase isn't tested: it is the core's, D10.) | Revert the step's commits. |
| 3 | GB-SDK | The consumer check: its Step 1 screenshot tests on the PR's tester, built with `make tester CONF=release`. | GB-SDK's tests pass, and its existing goldens are unchanged. GB-SDK posts STATUS:CLEAN on the PR. | — |

## Client review status

- [x] GB-SDK: STATUS:CLEAN at `7470c21` (review on #32, 2026-12-19). It confirmed its harness line (D7), the names and index (D3, D6), D8, D9 and D12, and that `poke` is still useful without an exact scanline (D10). Its one nit, that a picture is composed line by line, is in D4. Step 3: STATUS:CLEAN at `0fe3a0d` (review on #32, 2026-12-20).
- [x] SameBoy: drafted this TAD from GB-SDK's request.

## Downstream commitments

- **GB-SDK:**
  - Its harness reads `video_frame` by name, as the last column, when it passes `--screenshot-frames`, and doesn't take it as a watch.
  - It sets `--length` to cover LAST (D12), and treats exit 1 as a failed run.
  - It runs Step 3, and re-checks its goldens on the release.
- **SameBoy:** names the merged commit in a note to `../handoffs/GB-SDK/` (no tag, as GB-SDK said).

## Progress log

- 2026-12-19: GB-SDK's request (its D-6); SameBoy's note on frame numbering; GB-SDK's yes to numbering by video frame, with the wish that a script event's row shows its video frame (D7).
- 2026-12-19: the operator agreed to D-10. Drafted by the SameBoy lane.
- 2026-12-19: panel round 1 on #32 (lite): 1 of 3 CLEAN. All taken:
  - **Codex:** a `TIMA` write doesn't restart the timer; the divider keeps its phase, and a write just after a reload is ignored (`Core/memory.c:1495–1498`). D10 and Step 2 check 8 now say so.
  - **Sonnet:** D-10's source named a note since moved to `done/`; D7 now says GB-SDK confirms its harness line in review.
- 2026-12-19: panel round 2 (lite) CLEAN, 3 of 3, at `7470c21`. GB-SDK's consumer review CLEAN at `7470c21`. The operator's go was given on GB-SDK's clean.
- 2026-12-19: Steps 1 and 2 landed (`Tester/main.c`; `Misc/tester/lcdprobe.asm`, `check_screenshot_frames.py`). Evidence, on the Mac:
  - `make tester` into a scratch folder: builds clean (warnings are errors).
  - A baseline tester built the same way from `develop`'s `Tester/main.c`.
  - `python3 -I Misc/tester/check_screenshot_frames.py <new tester> <empty folder> <baseline tester>`: **all passed**, 22 checks:
    1. 1,000 pictures and index rows, numbered 100–1099, none outside the range;
    2. the trace's last column is `video_frame`; A pressed at tester frame 300 (video frame 300), first black picture 301;
    3. 10 `lcd_off` rows in a row, from video frame 500, each picture one colour;
    4. a range past `--length` exits 1 with `screenshot-frames: wrote 0 of 11`; `--jobs 2` and six malformed ranges are refused;
    5. without the flag, exit status, trace, `.bmp` and `.log` byte-identical to the baseline;
    6. `poke 0xC0F0 0x5A` at 50: row 50 `0x00`, row 51 `0x5A`;
    7. six malformed `poke` or unknown-verb lines are script errors naming line 2;
    8. `poke 0xFF05 0x42` at 80 with the timer stopped: `0x42` from row 81 on.
  - The drift D1 rests on, measured: at video frame 1,099 the tester's counter is at 1,104 (ratio 1.0046; 140,448 ÷ 139,810 = 1.00456).
- 2026-12-19: for Step 3, the PR's tester is built where GB-SDK's harness runs it, `build/bin/tester/sameboy_tester`, with `make tester CONF=release OBJ=build/obj-tester-release` (its own object folder, since `OBJ` is shared between `CONF`s). The same 22 checks pass on it, check 5 included. The previous build (1 December, a debug build) is kept in the session's scratchpad.
- 2026-12-19: full panel round 1 on the code, at `0fd0195`: CLEAN, 3 of 4. Codex's dissent:
  - **Medium, fixed:** a picture or index write that failed was still counted, so a full disk could pass. `write_picture()` now reports `ferror`; a picture counts only if its write and close succeeded, and a failed index marks the run short (D8). New check 4: a folder in picture 150's place gives exit 1 and `wrote 20 of 21`. 23 checks pass, on the debug and the release build.
  - **Low, kept:** `poke` ignores words after its value, as `press` and `release` always have.
- 2026-12-19: full panel round 2 at `0fe3a0d`: CLEAN, 4 of 4.
- 2026-12-20: Step 3, GB-SDK on the release build of `0fe3a0d`: its full check with goldens unchanged (suites and goldens VALID), and a smoke test on a real ROM covering the pictures, the index, the trace column and `poke`. STATUS:CLEAN. Its own per-frame screenshot tests come with its album section art engine.
- 2026-12-21: merged on GB-SDK's clean, under the operator's standing yes: `develop` at `16dcfc2`. The TAD is now frozen.
