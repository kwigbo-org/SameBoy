"""Frame recording checks: Step 2 of docs/tads/frame-recording.md (automated checks 1 and
3-7, the audio check and the picture-timing measurement). See README.md here.

Usage: python3 check_record.py <port> <folder>, against the app running joyprobe.gb from
<folder> (recordings are written beside the ROM), with nobody touching the keyboard.
joyprobe draws the whole screen black while it has A latched, white otherwise.
Each run writes its recordings under fresh names (check-<time>-<n>), and leaves them.
"""
import importlib.util
import os
import socket
import struct
import sys
import time

sys.dont_write_bytecode = True  # importing read_sbrec mustn't leave a __pycache__ in the repo
PORT = int(sys.argv[1])
FOLDER = sys.argv[2]
spec = importlib.util.spec_from_file_location("read_sbrec", os.path.join(os.path.dirname(os.path.abspath(__file__)), "read_sbrec.py"))
sbrec = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sbrec)

STAMP = time.strftime("%Y%m%dT%H%M%S")
results = []
serial = 0


def check(name, ok, detail=""):
    results.append(ok)
    print(("PASS " if ok else "FAIL ") + name + (": " + detail if detail else ""))


def fresh():
    global serial
    serial += 1
    return f"check-{STAMP}-{serial}"


class Client:
    def __init__(self, hello="HELLO"):
        for _ in range(50):
            self.s = socket.create_connection(("127.0.0.1", PORT), timeout=30)
            self.f = self.s.makefile("rb")
            reply = self.one(hello)
            if reply != "ERR busy":
                return
            self.close()
            time.sleep(0.1)
        raise SystemExit("port stayed busy")

    def send(self, *lines):
        self.s.sendall("".join(line + "\n" for line in lines).encode())
        return [self.f.readline().decode().rstrip("\n") for _ in lines]

    def one(self, line):
        return self.send(line)[0]

    def close(self):
        self.f.close()
        self.s.close()


def frames(reply):
    return int(reply.split()[1])


def records_of(name):
    return sbrec.read(os.path.join(FOLDER, name + ".sbrec"))


def consecutive(records):
    return all(b.frame == a.frame + 1 for a, b in zip(records, records[1:]))


def dark(record):
    rgb = record.rgb()
    return sum(rgb) / len(rgb) < 128


c = Client()
status = c.one("RECORD")
check("RECORD reports idle or stopped before any start", status == "OK idle" or status.startswith("OK stopped "), status)
c.one("RECORD STOP") if status.startswith("OK recording") else None

# 1) Numbering: 600 frames, matching FRAME
name = fresh()
r = c.send(f"RECORD START {name}", "WAIT 600", "RECORD STOP", "FRAME")
first = int(r[0].split()[2]) if r[0].startswith("OK ") else -1
check("RECORD START -> OK <file> <first-frame>", r[0] == f"OK {name}.sbrec {first}", r[0])
header, recs = records_of(name)
last = frames(r[1])
check("600 frames: records first..WAIT frame, consecutive",
      recs and recs[0].frame == first and recs[-1].frame == last and consecutive(recs) and header["numbered_by_port"],
      f"{len(recs)} records {recs[0].frame if recs else '-'}..{recs[-1].frame if recs else '-'}, START said {first}, WAIT said {last}")
check("RECORD STOP -> OK <records>, matching the file", r[2] == f"OK {len(recs)}", r[2])
check("about 600 records (WAIT 600 from the start boundary)", 600 <= len(recs) <= 602, str(len(recs)))
check("all pictures 160x144, white (A not held)",
      all(x.kind == 0 and (x.width, x.height) == (160, 144) and not dark(x) for x in recs))

# Picture timing (D22): which record first shows A pressed on stepped frame n
name = fresh()
c.one("PAUSE")
r = c.send(f"RECORD START {name}", "KEYS 10", "STEP 1", "KEYS 0", "STEP 4", "RECORD STOP", "RESUME")
n = frames(r[2])
header, recs = records_of(name)
first_dark = next((x.frame for x in recs if x.kind == 0 and dark(x)), None)
offset = None if first_dark is None else first_dark - n
check("picture timing measured (offset 0 or 1)", offset in (0, 1),
      f"A held on stepped frame {n}; first dark record {first_dark}; offset {offset}; records {[(x.frame, 'dark' if dark(x) else 'white') for x in recs]}")

# 4) Pause and step
name = fresh()
c.one("PAUSE")
c.one(f"RECORD START {name}")
time.sleep(1)
r = c.send("STEP 5", "RECORD STOP", "RESUME")
header, recs = records_of(name)
check("PAUSE records nothing for 1 s; STEP 5 records exactly 5", len(recs) == 5 and consecutive(recs) and r[1] == "OK 5",
      f"{len(recs)} records, STOP {r[1]}")

# 6) Names and errors
for bad in ("a/b", "..", "a..b", ".hidden", "x*y", "x" * 65, "x+y"):
    reply = c.one(f"RECORD START {bad}")
    check(f"name {bad[:12]!r} -> ERR bad argument", reply == "ERR bad argument", reply)
existing = fresh()
c.send(f"RECORD START {existing}", "RECORD STOP")
check("an existing name -> ERR exists", c.one(f"RECORD START {existing}") == "ERR exists")
check("RECORD STOP while idle -> ERR not recording", c.one("RECORD STOP") == "ERR not recording")
name = fresh()
r = c.send(f"RECORD START {name}", f"RECORD START {fresh()}", "RECORD")
check("RECORD START while recording -> ERR busy", r[1] == "ERR busy", r[1])
check("RECORD while recording -> OK recording <file> <first> <records>",
      r[2].startswith(f"OK recording {name}.sbrec "), r[2])

# 3) A client disconnecting mid-recording leaves the recording running
c.close()
time.sleep(0.5)
c = Client()
r = c.send("RECORD", "WAIT 30", "RECORD STOP")
header, recs = records_of(name)
check("after a reconnect: still recording, numbers unbroken",
      r[0].startswith(f"OK recording {name}.sbrec") and consecutive(recs) and recs[-1].frame == frames(r[1]),
      f"{r[0]}; {len(recs)} records")

# 7) Speed, while recording with audio, in both client shapes
name = fresh()
r = c.send(f"RECORD START {name} audio")
check("RECORD START <name> audio", r[0].startswith(f"OK {name}.sbrec "), r[0])
# RoS-Map's controller shape: KEYS + WAIT 1 + several READs per frame, three groups in flight
group = "KEYS 0\nWAIT 1\nREAD FF80 2\nREAD C000 2\nREAD C010 2\n".encode()
N, DEPTH = 600, 3
c.s.sendall(group * DEPTH)
sent, numbers = DEPTH, []
while len(numbers) < N:
    lines = [c.f.readline().decode().rstrip("\n") for _ in range(5)]
    if lines[0] != "OK" or not all(x.startswith("OK ") for x in lines[1:]):
        raise SystemExit(f"controller pipeline reply: {lines}")
    numbers.append(frames(lines[1]))
    if sent < N:
        c.s.sendall(group)
        sent += 1
gaps = [(a, b) for a, b in zip(numbers, numbers[1:]) if b != a + 1]
check("controller shape (KEYS + WAIT 1 + 3 READs, 3 deep) while recording: no frame skipped", not gaps, str(gaps[:5]))
r = c.send("RECORD STOP")
c.close()

header, recs = records_of(name)
wav = open(os.path.join(FOLDER, name + ".wav"), "rb").read()
rate, = struct.unpack_from("<I", wav, 24)
data_bytes, = struct.unpack_from("<I", wav, 40)
check("audio: header flag, and the WAV holds exactly the last record's sample count",
      header["audio"] and data_bytes == len(wav) - 44 and data_bytes // 4 == recs[-1].samples,
      f"WAV {data_bytes // 4} samples at {rate} Hz, last record says {recs[-1].samples}")
per_frame = [b.samples - a.samples for a, b in zip(recs, recs[1:])]
expected = rate * 70224 / 4194304
check("audio: about one frame of samples per record",
      per_frame and all(abs(x - expected) <= 2 for x in per_frame),
      f"{min(per_frame)}..{max(per_frame)} per record, expected about {expected:.1f}")

# 5) Watch-only clients can record; and the watcher's pipelined shape while recording
w = Client("HELLO watch")
name = fresh()
w.one(f"RECORD START {name}")
batch = "WAIT 1\nREAD C002 1\n".encode()
w.s.sendall(batch * 40)
sent, numbers = 40, []
while len(numbers) < N:
    lines = [w.f.readline().decode().rstrip("\n") for _ in range(2)]
    numbers.append(frames(lines[0]))
    if sent < N:
        w.s.sendall(batch)
        sent += 1
r = w.one("RECORD STOP")
w.close()
gaps = [(a, b) for a, b in zip(numbers, numbers[1:]) if b != a + 1]
check("watcher shape (pipelined WAIT 1 + READ) while recording: no frame skipped", not gaps, str(gaps[:5]))
header, recs = records_of(name)
check("a watcher can record", r.startswith("OK ") and len(recs) >= N and consecutive(recs), f"{r}, {len(recs)} records")

print(f"{sum(results)}/{len(results)} passed" + (f"; picture offset {offset}" if offset is not None else ""))
sys.exit(0 if all(results) else 1)
