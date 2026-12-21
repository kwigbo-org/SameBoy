#!/usr/bin/env python3
"""Checks for sameboy_tester's --screenshot-frames and the poke script verb.

Design: docs/tads/tester-frame-screenshots.md (Steps 1 and 2, checks 1-8).

usage: check_screenshot_frames.py <tester> <work-folder> [<baseline-tester>]

<tester> is the sameboy_tester to check, built with its boot ROMs beside it
(`make tester`). <work-folder> must be empty or new; the ROM, scripts and
outputs go there. <baseline-tester> is a tester built from `develop` before
this change, for check 5 (output unchanged without the new flag); without
it, check 5 is skipped and says so.

Needs RGBDS (rgbasm, rgblink, rgbfix) on PATH. Exits 0 only if every check
that ran passed.
"""
import os
import shutil
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
failures = []


def check(name, ok, detail=""):
    print(("PASS " if ok else "FAIL ") + name + (": " + detail if detail else ""))
    if not ok:
        failures.append(name)


def run(args, cwd):
    return subprocess.run(args, cwd=cwd, capture_output=True, text=True)


def build_rom(work):
    src = os.path.join(HERE, "lcdprobe.asm")
    obj = os.path.join(work, "lcdprobe.o")
    rom = os.path.join(work, "lcdprobe.gb")
    for cmd in (["rgbasm", "-o", obj, src],
                ["rgblink", "-o", rom, obj],
                ["rgbfix", "-v", "-p", "0", "-t", "LCDPROBE", rom]):
        r = subprocess.run(cmd, capture_output=True, text=True)
        if r.returncode != 0:
            sys.exit("couldn't build lcdprobe.gb: " + " ".join(cmd) + "\n" + r.stderr)
    return rom


def fresh_rom(work, rom, tag):
    """A copy of the ROM under its own name, so each run's outputs are separate."""
    folder = os.path.join(work, tag)
    os.makedirs(folder)
    path = os.path.join(folder, "probe.gb")
    shutil.copyfile(rom, path)
    return folder, path


def write_script(folder, lines):
    path = os.path.join(folder, "script.txt")
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")
    return path


def read_index(folder):
    with open(os.path.join(folder, "probe.frames.tsv")) as f:
        header = f.readline().rstrip("\n").split("\t")
        return header, [dict(zip(header, line.rstrip("\n").split("\t"))) for line in f]


def read_trace(path):
    with open(path) as f:
        lines = [l.rstrip("\n") for l in f if not l.startswith("#")]
    header = lines[0].split("\t")
    return header, [dict(zip(header, l.split("\t"))) for l in lines[1:]]


def bmp_pixels(path):
    with open(path, "rb") as f:
        data = f.read()
    offset = struct.unpack_from("<I", data, 10)[0]
    width = struct.unpack_from("<i", data, 18)[0]
    height = abs(struct.unpack_from("<i", data, 22)[0])
    return [data[i:i + 4] for i in range(offset, offset + width * height * 4, 4)]


def brightness(pixel):
    return sum(pixel)


def main():
    if len(sys.argv) not in (3, 4):
        sys.exit(__doc__)
    tester = os.path.abspath(sys.argv[1])
    work = os.path.abspath(sys.argv[2])
    baseline = os.path.abspath(sys.argv[3]) if len(sys.argv) == 4 else None
    os.makedirs(work, exist_ok=True)
    if os.listdir(work):
        sys.exit("work folder must be empty: " + work)
    rom = build_rom(work)

    # 1) A 1,000-picture range: every picture, every index row, none missing.
    folder, path = fresh_rom(work, rom, "range")
    r = run([tester, "--dmg", "--length", "20", "--screenshot-frames", "100-1099", path], folder)
    header, rows = read_index(folder)
    numbers = [int(row["video_frame"]) for row in rows]
    files_ok = all(os.path.exists(os.path.join(folder, "probe.%d.bmp" % n)) for n in range(100, 1100))
    check("1) 1,000 pictures and index rows, numbered 100..1099",
          r.returncode == 0 and numbers == list(range(100, 1100)) and files_ok
          and header == ["video_frame", "tester_frame", "type", "file"],
          "exit %d, %d rows, files %s" % (r.returncode, len(rows), "all there" if files_ok else "missing"))
    check("1) no picture outside the range",
          not os.path.exists(os.path.join(folder, "probe.99.bmp"))
          and not os.path.exists(os.path.join(folder, "probe.1100.bmp")))

    # 2) A pressed at tester frame T: the first black picture is trace row T's video frame, or the next.
    folder, path = fresh_rom(work, rom, "press")
    T = 300
    script = write_script(folder, ["%d press A" % T, "%d release A" % (T + 60)])
    trace = os.path.join(folder, "trace.tsv")
    r = run([tester, "--dmg", "--length", "8", "--script", script, "--trace-out", trace,
             "--watch", "0xC000", "--screenshot-frames", "280-400", path], folder)
    theader, trows = read_trace(trace)
    row = next(x for x in trows if int(x["frame"]) == T)
    v = int(row["video_frame"])
    _, rows = read_index(folder)
    first_black = next((int(x["video_frame"]) for x in rows
                        if all(brightness(p) < 64 for p in bmp_pixels(os.path.join(folder, x["file"])))), None)
    check("2) trace's last column is video_frame", theader[-1] == "video_frame", "header %s" % theader)
    check("2) first black picture is the press row's video frame or the next",
          r.returncode == 0 and first_black in (v, v + 1),
          "press at tester frame %d, video frame %d; first black %s" % (T, v, first_black))

    # 3) B pressed: about 10 consecutive lcd_off rows, each picture one colour.
    folder, path = fresh_rom(work, rom, "lcdoff")
    script = write_script(folder, ["500 press B", "520 release B"])
    r = run([tester, "--dmg", "--length", "12", "--script", script,
             "--screenshot-frames", "480-600", path], folder)
    _, rows = read_index(folder)
    off = [x for x in rows if x["type"] == "lcd_off"]
    off_numbers = [int(x["video_frame"]) for x in off]
    consecutive = off_numbers == list(range(off_numbers[0], off_numbers[0] + len(off_numbers))) if off else False
    uniform = all(len(set(bmp_pixels(os.path.join(folder, x["file"])))) == 1 for x in off)
    check("3) a run of 9-11 lcd_off rows, consecutive, each picture one colour",
          r.returncode == 0 and 9 <= len(off) <= 11 and consecutive and uniform,
          "%d lcd_off rows from %s; types seen %s"
          % (len(off), off_numbers[:1], sorted(set(x["type"] for x in rows))))

    # 4) A short run exits 1 with the message; --jobs 2 and bad ranges are refused.
    folder, path = fresh_rom(work, rom, "short")
    r = run([tester, "--dmg", "--length", "5", "--screenshot-frames", "2000-2010", path], folder)
    check("4) a range past --length exits 1",
          r.returncode == 1 and "screenshot-frames: wrote 0 of 11" in r.stderr,
          "exit %d, stderr tail %r" % (r.returncode, r.stderr.strip().splitlines()[-1:]))
    folder, path = fresh_rom(work, rom, "unwritable")
    os.makedirs(os.path.join(folder, "probe.150.bmp"))  # a folder where picture 150 should go
    r = run([tester, "--dmg", "--length", "4", "--screenshot-frames", "140-160", path], folder)
    check("4) a picture that can't be written fails the run",
          r.returncode == 1 and "can't write" in r.stderr and "wrote 20 of 21" in r.stderr,
          "exit %d, stderr tail %r" % (r.returncode, r.stderr.strip().splitlines()[-2:]))
    r = run([tester, "--dmg", "--jobs", "2", "--screenshot-frames", "0-1", path], folder)
    check("4) --jobs 2 is refused", r.returncode == 1 and "incompatible with --jobs" in r.stderr)
    for bad in ("5-3", "abc", "0-3600", "1-", "-1", "1-2x"):
        r = run([tester, "--dmg", "--screenshot-frames", bad, path], folder)
        check("4) range %r is refused" % bad, r.returncode == 1 and "expects FIRST-LAST" in r.stderr)

    # 5) Without the new flag, output is byte-identical to the baseline's.
    if baseline:
        outputs = {}
        for name, binary in (("new", tester), ("base", baseline)):
            # The same ROM path for both, so the trace's "# rom:" line matches
            shared = os.path.join(work, "same")
            if os.path.exists(shared):
                shutil.rmtree(shared)
            os.makedirs(shared)
            rom_path = os.path.join(shared, "probe.gb")
            shutil.copyfile(rom, rom_path)
            script = write_script(shared, ["60 press A", "90 release A", "120 press B", "130 release B"])
            r = run([binary, "--dmg", "--length", "4", "--script", script,
                     "--trace-out", os.path.join(shared, "trace.tsv"), "--watch", "0xC000,0xFF47", rom_path], shared)
            outputs[name] = (r.returncode,) + tuple(
                open(os.path.join(shared, f), "rb").read() for f in ("trace.tsv", "probe.bmp", "probe.log")
                if os.path.exists(os.path.join(shared, f)))
        check("5) without the flag: exit, trace, .bmp and .log byte-identical to the baseline",
              outputs["new"] == outputs["base"],
              "%d files each" % (len(outputs["new"]) - 1))
    else:
        print("SKIP 5) no baseline tester given")

    # 6) poke to WRAM shows in a watch from the next row.
    folder, path = fresh_rom(work, rom, "poke")
    script = write_script(folder, ["50 poke 0xC0F0 0x5A", "80 poke 0xFF05 0x42"])
    trace = os.path.join(folder, "trace.tsv")
    r = run([tester, "--dmg", "--length", "3", "--script", script, "--trace-out", trace,
             "--watch", "0xC0F0,0xFF05", path], folder)
    _, trows = read_trace(trace)
    by_frame = {int(x["frame"]): x for x in trows}
    check("6) poke 0xC0F0 0x5A at 50: 0x5A from row 51",
          r.returncode == 0 and by_frame[50]["0xC0F0"] != "0x5A" and by_frame[51]["0xC0F0"] == "0x5A"
          and by_frame[100]["0xC0F0"] == "0x5A",
          "row 50 %s, row 51 %s" % (by_frame[50]["0xC0F0"], by_frame[51]["0xC0F0"]))

    # 8) poke TIMA with the timer stopped: exactly the value, and it stays.
    check("8) poke 0xFF05 0x42 at 80, timer stopped: 0x42 from row 81 on",
          by_frame[80]["0xFF05"] != "0x42" and all(by_frame[n]["0xFF05"] == "0x42" for n in (81, 90, 150)),
          "row 80 %s, row 81 %s" % (by_frame[80]["0xFF05"], by_frame[81]["0xFF05"]))

    # 7) Bad poke lines are script errors naming the line.
    for n, line in enumerate(("10 poke 0xC0F0", "10 poke C0F0 0x5A", "10 poke 0x10000 0x00",
                              "10 poke 0xC000 0x100", "10 poke 0xC000 5A", "10 jump 0xC000 0x00")):
        folder, path = fresh_rom(work, rom, "bad-%d" % n)
        script = write_script(folder, ["# a comment", line])
        r = run([tester, "--dmg", "--length", "1", "--script", script, path], folder)
        check("7) %r is a script error naming line 2" % line,
              r.returncode == 1 and "line 2" in r.stderr, r.stderr.strip().splitlines()[-1] if r.stderr else "")

    print()
    if failures:
        print("%d failed" % len(failures))
        sys.exit(1)
    print("all passed")


if __name__ == "__main__":
    main()
