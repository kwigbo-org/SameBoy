"""Watch-only connection checks: Step 1 of docs/tads/remote-watch-mode.md (checks 1-4 and 6),
plus a controller-to-watcher hand-over. See README.md here.
Usage: python3 check_watch.py <port>, against the app running joyprobe.gb, with nobody
touching the keyboard or controller (the checks expect no key pressed).
joyprobe latches the d-pad nibble at C000 and the button nibble at C001 just after each
vblank (a 0 bit means pressed), counts frames at C002, and latches again at LY 100 into
C010/C011."""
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


def connect(hello):
    """Connects and sends the first line, retrying while a previous client is still
    being torn down (the port answers ERR busy until the socket thread notices)."""
    for _ in range(50):
        c = Client()
        reply = c.one(hello)
        if reply != "ERR busy":
            return c, reply
        c.close()
        time.sleep(0.1)
    raise SystemExit("port stayed busy")


def frames(reply):
    return int(reply.split()[1])


def byte(reply):
    return int(reply.split()[1], 16)


def no_keys(c):
    """Both of the probe's latches read no key, in the frame after this call."""
    r = c.send("WAIT 1", "READ C000 2", "READ C010 2")
    return r[1] == "OK 0F0F" and r[2] == "OK 0F0F", str(r[1:])


# 1) The two greetings
w, reply = connect("HELLO watch")
check("HELLO watch -> OK sameboy-remote 2 watch", reply == "OK sameboy-remote 2 watch", reply)
w.one("BYE")
w.close()
c, reply = connect("HELLO")
check("plain HELLO -> OK sameboy-remote 1, unchanged", reply == "OK sameboy-remote 1", reply)

# 4) ...in a controlling connection, HELLO watch later is refused and HELLO still works
check("controller: later HELLO watch -> ERR bad argument", c.one("HELLO watch") == "ERR bad argument")
check("controller: later HELLO -> OK sameboy-remote 1", c.one("HELLO") == "OK sameboy-remote 1")
c.one("BYE")
c.close()

w, _ = connect("HELLO watch")
check("watcher: later HELLO -> ERR bad argument", w.one("HELLO") == "ERR bad argument")
check("watcher: later HELLO watch -> OK sameboy-remote 2 watch",
      w.one("HELLO watch") == "OK sameboy-remote 2 watch")

# 2) A watcher can't touch the game
r = w.send("FRAME", "KEYS 10", "PAUSE", "RESUME", "STEP 1", "KEYS", "STEP x")
check("watcher: KEYS/PAUSE/RESUME/STEP -> ERR watch only, arguments unchecked",
      r[1:] == ["ERR watch only"] * 6, str(r[1:]))
time.sleep(0.5)
r2 = w.one("FRAME")
check("watcher: FRAME still running and rising after PAUSE",
      r2.endswith(" running") and frames(r2) > frames(r[0]) + 10, f"{r[0]} -> {r2}")
ok, detail = no_keys(w)
check("watcher: KEYS 10 pressed nothing (both latches)", ok, detail)

# 3) One client at a time, of either kind
for hello in ("HELLO", "HELLO watch"):
    other = Client()
    reply = other.one(hello)
    check(f"second connection ({hello}) while watched -> ERR busy", reply == "ERR busy", reply)
    other.close()
check("the watcher is still served", w.one("FRAME").startswith("OK "))

# 6) Every frame, with several READs from the same boundary
N, DEPTH = 600, 40
batch = "WAIT 1\nREAD C002 1\nREAD C010 2\n".encode()
sent = DEPTH
w.s.sendall(batch * DEPTH)
samples = []
start = time.time()
while len(samples) < N:
    lines = [w.f.readline().decode().rstrip("\n") for _ in range(3)]
    if not all(line.startswith("OK ") for line in lines):
        raise SystemExit(f"pipeline reply: {lines}")
    samples.append((frames(lines[0]), byte(lines[1]), lines[2]))
    if sent < N:
        w.s.sendall(batch)
        sent += 1
elapsed = time.time() - start
numbers = [s[0] for s in samples]
gaps = [(a, b) for a, b in zip(numbers, numbers[1:]) if b != a + 1]
check(f"{N} pipelined WAIT 1s: no frame skipped", not gaps,
      f"frames {numbers[0]}..{numbers[-1]} in {elapsed:.1f} s" + (f", gaps {gaps[:5]}" if gaps else ""))
offset = (samples[0][1] - samples[0][0]) % 256
mismatched = [s for s in samples if (s[1] - s[0]) % 256 != offset]
check("the game counter behind each WAIT matches its frame number (same boundary)",
      not mismatched, f"{len(mismatched)} mismatched" + (f", e.g. {mismatched[:3]}" if mismatched else ""))
check("late latch read no key throughout", all(s[2] == "OK 0F0F" for s in samples))
w.one("BYE")
w.close()

# Hand-over: a controller holding A disconnects, a watcher connects at once; the
# controller's release still happens (the acceptClient fix, remote-watch-mode.md D17)
c, _ = connect("HELLO")
r = c.send("KEYS 10", "WAIT 3", "READ C001 1")
check("controller: KEYS 10 presses A", byte(r[2]) & 0x0F == 0x0E, r[2])
c.close()  # abrupt, no BYE
w, reply = connect("HELLO watch")
time.sleep(0.2)
ok, detail = no_keys(w)
check("controller -> watcher: A released, watcher pressed nothing", ok, detail)
w.one("BYE")
w.close()

print(f"{sum(results)}/{len(results)} passed")
sys.exit(0 if all(results) else 1)
