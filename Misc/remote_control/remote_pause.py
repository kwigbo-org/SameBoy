"""Remote-pause the SameBoy app and watch the port while you try things by hand.

Usage: python3 remote_pause.py [port] [seconds]     (defaults: 8765, 60)

It sends PAUSE, then twice a second prints FRAME and a READ, so you can see what the
port reports while you, in the app:
  - use menus, resize the window, save a state: no beachball, FRAME stays put;
  - take a screenshot, use Emulation > Pause and resume, Reset: the client stays
    connected and FRAME still says "paused" afterwards;
  - break into the debugger (or Emulation > Pause): FRAME says "stopped" and READ
    replies "ERR not running" within about 100 ms;
  - connect a link cable to another open game: FRAME says "stopped" until you
    disconnect it.
Press Ctrl-C to stop early. On exit it sends BYE, which resumes the game.
For the close/quit checks, close the window or quit the app while this runs: the
app should close cleanly, and this script should report the connection ending.
"""
import socket
import sys
import time

port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
seconds = int(sys.argv[2]) if len(sys.argv) > 2 else 60

s = socket.create_connection(("127.0.0.1", port), timeout=5)
f = s.makefile("rb")


def send(line):
    s.sendall((line + "\n").encode())
    reply = f.readline().decode()
    if not reply:
        raise ConnectionError("connection closed by the app")
    return reply.strip()


try:
    print(send("HELLO"))
    print("PAUSE ->", send("PAUSE"))
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        t0 = time.monotonic()
        frame = send("FRAME")
        read = send("READ C000 4")
        ms = (time.monotonic() - t0) * 1000
        print(f"{frame:24} {read:20} ({ms:.0f} ms)")
        time.sleep(0.5)
    print("BYE ->", send("BYE"))
except KeyboardInterrupt:
    print("BYE ->", send("BYE"))
except (ConnectionError, OSError) as e:
    print("connection ended:", e)
