"""Hold a remote-control connection open so you can check the SameBoy app by hand.

Usage: python3 remote_hold.py [port] [seconds]     (defaults: 8765, 30)

While it runs, the app's title should end in " (remote)" and the keyboard,
controller and mouse should do nothing to the game. It prints FRAME once a
second; hold the turbo key and the numbers should climb faster. When it
exits, the title and local input should come back.
"""
import socket
import sys
import time

port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
seconds = int(sys.argv[2]) if len(sys.argv) > 2 else 30

s = socket.create_connection(("127.0.0.1", port), timeout=5)
f = s.makefile("rb")


def send(line):
    s.sendall((line + "\n").encode())
    return f.readline().decode().strip()


print(send("HELLO"))
last = None
for _ in range(seconds):
    reply = send("FRAME")
    frames = int(reply.split()[1])
    rate = "" if last is None else f"  (+{frames - last}/s)"
    print(reply + rate)
    last = frames
    time.sleep(1)
print(send("BYE"))
