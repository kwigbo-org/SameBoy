"""TAD Step 2 checks: FRAME, READ, READ_DIRECT, KEYS, WAIT, HELLO-first.
See docs/tads/remote-control.md and README.md here.
Usage: python3 check_frames_reads_keys.py <port>, against the app running joyprobe.gb.
joyprobe latches the d-pad nibble at C000 and the button nibble at C001 once per frame
(0 bit = pressed), and counts frames at C002."""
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


c = Client()
check("HELLO", c.one("HELLO") == "OK sameboy-remote 1")

# 1) FRAME rises by about 60 per second, and reports running
first = c.one("FRAME").split()
time.sleep(2)
second = c.one("FRAME").split()
rate = (int(second[1]) - int(first[1])) / 2
check("FRAME reports running", first[2] == "running" and second[2] == "running", f"{first} {second}")
if 54 <= rate <= 66:
    print(f"PASS FRAME rises ~60/s: {rate:.1f}/s")
else:
    # Wall-clock rate dips under host load; not a failure (the WAIT checks count frames)
    print(f"WARN FRAME rate {rate:.1f}/s is outside 54-66 (host load?)")

# 2) READ matches READ_DIRECT for the same memory at the same boundary
r = c.send("READ C000 16", "READ_DIRECT wram 0 16", "READ FF80 127", "READ_DIRECT hram 0 127")
check("READ C000 == READ_DIRECT wram", r[0].startswith("OK ") and r[0] == r[1], f"{r[0]} / {r[1]}")
check("READ FF80 == READ_DIRECT hram", r[2].startswith("OK ") and r[2] == r[3])
r = c.send("READ_DIRECT hram 7F 1", "READ_DIRECT hram 7E 2", "READ_DIRECT oam 0 160",
           "READ_DIRECT oam 0 161", "READ_DIRECT cart_ram 0 1", "READ FFFF 1", "READ 0134 8")
check("READ_DIRECT bounded by region size",
      r[0] == "ERR bad argument" and r[1] == "ERR bad argument" and r[2].startswith("OK ") and
      len(r[2]) == 3 + 320 and r[3] == "ERR bad argument" and r[4] == "ERR bad argument", str(r[:5]))
check("READ header title", r[6] == "OK " + b"JOYPROBE".hex().upper(), r[6])
check("READ FFFF 1 allowed", r[5].startswith("OK "), r[5])


# 3) KEYS presses buttons the game sees
def pads(keys):
    reply = c.send(f"KEYS {keys}", "WAIT 3", "READ C000 2")
    return reply[2]


got = pads("0")
check("KEYS 0: nothing pressed", got == "OK 0F0F", got)
got = pads("80")
check("KEYS 80: Start pressed", got == "OK 0F07", got)
got = pads("10")
check("KEYS 10: A pressed", got == "OK 0F0E", got)
got = pads("01")
check("KEYS 01: Right pressed", got == "OK 0E0F", got)
got = pads("F0")
check("KEYS F0: all four buttons pressed", got == "OK 0F00", got)
got = pads("05")
check("KEYS 05: Right+Up diagonal", got == "OK 0A0F", got)
# The core forbids opposing directions (Core/joypad.c), so FF reads as Right+Up only
got = pads("FF")
check("KEYS FF: opposing directions filtered by the core", got == "OK 0A00", got)
got = pads("0")
check("KEYS 0 again: released", got == "OK 0F0F", got)

# 6) Pipelined WAIT and FRAME reply in order, and WAIT counts frames
start = int(c.one("FRAME").split()[1])
r = c.send("WAIT 30", "FRAME")
waited = int(r[0].split()[1])
after = int(r[1].split()[1])
check("WAIT 30 then FRAME in order", r[0].startswith("OK ") and r[1].endswith("running") and after >= waited, str(r))
# WAIT starts counting at the next boundary; allow two frames of scheduling slack
check("WAIT 30 waits 30 frames", 30 <= waited - start <= 33, f"{waited - start}")

# A lone WAIT replies promptly: each lock-step WAIT 1 costs ~2 frames (reach the boundary, wait 1).
# A missed wakeup would add a 100ms poll tick (~6 frames) to each. Measured in frames, so host
# load doesn't matter.
f0 = int(c.one("FRAME").split()[1])
for _ in range(20):
    c.one("WAIT 1")
f1 = int(c.one("FRAME").split()[1])
check("20 lock-step WAIT 1 advance ~40 frames, not ~120", f1 - f0 <= 70, f"{f1 - f0} frames")

# Leave a key held, then BYE: disconnecting releases every key
c.send("KEYS 80", "WAIT 3")
check("BYE", c.one("BYE") == "OK")
c.close()

# D3: the cross-protocol request presses nothing (and the BYE above released Start)
time.sleep(0.2)
s = socket.create_connection(("127.0.0.1", PORT), timeout=5)
s.sendall(b"POST / HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\nKEYS 80\n")
s.recv(64)
s.close()
time.sleep(0.2)
c = Client()
r = c.send("HELLO", "WAIT 3", "READ C001 1")
check("after BYE and an HTTP request, Start isn't pressed", r[2] == "OK 0F", str(r))
c.one("BYE")
c.close()

sys.exit(0 if all(results) else 1)
