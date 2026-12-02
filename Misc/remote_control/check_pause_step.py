"""TAD Step 3 checks: PAUSE, STEP, KEYS timing from a pause, disconnect-resume.
See docs/tads/remote-control.md and README.md here.
Usage: python3 check_pause_step.py <port>, against the app running joyprobe.gb.
joyprobe latches the d-pad nibble at C000 and the button nibble at C001 just after each
vblank, and increments a frame counter at C002, so the game itself counts stepped frames."""
import socket
import sys
import time

PORT = int(sys.argv[1])
results = []


def check(name, ok, detail=""):
    results.append(ok)
    print(("PASS " if ok else "FAIL ") + name + (": " + detail if detail else ""))


class Client:
    def __init__(self):
        self.s = socket.create_connection(("127.0.0.1", PORT), timeout=5)
        self.f = self.s.makefile("rb")

    def send(self, *lines):
        self.s.sendall("".join(line + "\n" for line in lines).encode())
        return [self.f.readline().decode().rstrip("\n") for _ in lines]

    def one(self, line):
        return self.send(line)[0]

    def close(self):
        # The makefile reader holds the socket open too; close both, or nothing disconnects
        self.f.close()
        self.s.close()


def frames(reply):
    return int(reply.split()[1])


def byte(reply):
    return int(reply.split()[1], 16)


c = Client()
c.one("HELLO")

# 1) PAUSE holds the game: FRAME and the game's own counter don't move for 3 s
r = c.send("PAUSE", "FRAME", "READ C002 1")
paused_at = frames(r[0])
check("PAUSE replies and FRAME reports paused", r[1] == f"OK {paused_at} paused", str(r[:2]))
time.sleep(3)
r2 = c.send("FRAME", "READ C002 1")
check("paused 3 s: FRAME unchanged", r2[0] == f"OK {paused_at} paused", r2[0])
check("paused 3 s: game counter unchanged", r2[1] == r[2], f"{r[2]} -> {r2[1]}")

# Commands that don't apply while paused
check("WAIT while paused -> ERR paused", c.one("WAIT 5") == "ERR paused")

# 2) STEP n runs exactly n frames, by FRAME and by the game's own counter
before = byte(c.one("READ C002 1"))
r = c.send("STEP 10", "FRAME", "READ C002 1")
check("STEP 10 advances FRAME by exactly 10", frames(r[0]) == paused_at + 10 and r[1] == f"OK {paused_at + 10} paused", str(r[:2]))
check("STEP 10 advances the game counter by exactly 10", (byte(r[2]) - before) % 256 == 10, f"{before:02X} -> {r[2]}")
before = byte(r[2])
r = c.send("STEP 60", "READ C002 1")
check("STEP 60 advances the game counter by exactly 60", (byte(r[1]) - before) % 256 == 60, f"{before:02X} -> {r[1]}")

# 3) R1: a mask set while paused is in effect for the first stepped frame, and only it
# C001 is latched just after vblank (inside the core's key-bounce window), C011 at LY 100
r = c.send("KEYS 10", "STEP 1", "READ C001 2", "READ C011 1", "KEYS 0", "STEP 1", "READ C001 2", "READ C011 1")
print(f"INFO early latch C001 after press/release: {r[2]} / {r[6]}")
# With bounce emulation off while connected, even the read right after vblank (where games read
# the joypad) sees a press or release on the first stepped frame. Repeat: bounce was semi-random.
early = []
for _ in range(10):
    r2 = c.send("KEYS 10", "STEP 1", "READ C001 1", "KEYS 0", "STEP 1", "READ C001 1")
    early.append((r2[2], r2[5]))
check("early latch: press and release land on the first stepped frame, 10 of 10",
      all(p == "OK 0E" and q == "OK 0F" for p, q in early), str(early))
check("KEYS 10; STEP 1: A seen in the first stepped frame (late latch)", r[3] == "OK 0E", r[3])
check("KEYS 0; STEP 1: A released in the next frame (late latch)", r[7] == "OK 0F", r[7])
check("each STEP 1 is one game frame", (int(r[6][5:7], 16) - int(r[2][5:7], 16)) % 256 == 1, f"{r[2]} {r[6]}")

# 4) RESUME runs freely again; STEP while running is refused
r = c.send("RESUME", "STEP 1")
check("STEP while running -> ERR not paused", r[1] == "ERR not paused", r[1])
f0 = frames(c.one("FRAME"))
time.sleep(1)
f1 = c.one("FRAME")
check("RESUME: FRAME runs again", f1.endswith("running") and frames(f1) - f0 > 30, f"{f0} -> {f1}")

# 5) A client disconnecting while remote-paused resumes the game
c.one("PAUSE")
c.close()  # no BYE: an abrupt disconnect
time.sleep(0.5)
c = Client()
c.one("HELLO")
f0 = c.one("FRAME")
time.sleep(1)
f1 = c.one("FRAME")
check("disconnect while paused resumes the game", f1.endswith("running") and frames(f1) - frames(f0) > 30, f"{f0} -> {f1}")
c.one("BYE")
c.close()

sys.exit(0 if all(results) else 1)
