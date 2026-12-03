"""Watch joyprobe.gb through a watch-only connection while you play, for the by-hand
checks of docs/tads/remote-watch-mode.md Step 1 (checks 7-9).

Usage: python3 remote_watch.py [port] [rounds] [--reconnect]   (defaults: 8765, 30)

Each round, about half a second, reads 30 consecutive frames of joyprobe's two joypad latches and
prints the keys the game saw in them, with any frame where they differed.

- Check 7: while it runs, the title ends in " (watched)", and the keyboard,
  controller, rapid fire and mouse-control A all still work.
- Check 8: hold A. Every line shows A.
- Check 9: run with --reconnect, which drops and reopens the watch connection
  every round, and hold a direction throughout. Every line should still show
  it. A watcher's disconnect must not release your keys.
"""
import socket
import sys

args = [a for a in sys.argv[1:] if not a.startswith("--")]
port = int(args[0]) if args else 8765
rounds = int(args[1]) if len(args) > 1 else 30
reconnect = "--reconnect" in sys.argv

NAMES = ["Right", "Left", "Up", "Down", "A", "B", "Select", "Start"]


def connect():
    s = socket.create_connection(("127.0.0.1", port), timeout=5)
    f = s.makefile("rb")
    s.sendall(b"HELLO watch\n")
    hello = f.readline().decode().strip()
    if hello != "OK sameboy-remote 2 watch":
        raise SystemExit(f"not a watch-only port: {hello!r}")
    return s, f


def keys(dpad, buttons):
    held = [NAMES[i] for i in range(4) if not dpad >> i & 1]
    held += [NAMES[4 + i] for i in range(4) if not buttons >> i & 1]
    return "+".join(held) or "none"


s, f = connect()
print("connected: OK sameboy-remote 2 watch")
for second in range(rounds):
    if reconnect and second:
        s.sendall(b"BYE\n")
        f.readline()
        f.close()
        s.close()
        s, f = connect()
    s.sendall(b"WAIT 1\nREAD C000 2\nREAD C010 2\n" * 30)
    seen = []
    errors = 0
    for _ in range(30):
        # Every command gets one reply line, OK or ERR, so read all three either way
        frame, early, late = (f.readline().decode().split() for _ in range(3))
        if not all(r and r[0] == "OK" for r in (frame, early, late)):
            errors += 1  # e.g. ERR not running while the game is paused
            continue
        a, b = (keys(int(r[1][:2], 16), int(r[1][2:], 16)) for r in (early, late))
        seen.append(a if a == b else f"{a}/{b}")
    if errors:
        seen.append(f"{errors} frames not running")
    summary = sorted(set(seen), key=seen.index)
    print(f"{second + 1:3}  " + ", ".join(summary) + ("  (reconnected)" if reconnect and second else ""))
s.sendall(b"BYE\n")
f.readline()
