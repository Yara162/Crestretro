#!/usr/bin/env python3
"""Drive the TSW-1060 setup root shell (busybox telnetd -l bash on :2323).

Usage:
  python tsw-sh.py "command; another command"
  echo "cmds" | python tsw-sh.py
  python tsw-sh.py --host 10.0.5.203 "id"

Host resolution: --host arg, else $PANEL, else default below.
Handles telnet IAC negotiation and brackets output with a sentinel so we get
exactly the command's output (and its exit status) back.
"""
import os, sys, socket, time, re

DEFAULT_HOST = "10.0.5.203"
PORT = 2323
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240

def strip_iac(data, sock):
    """Remove telnet IAC sequences; refuse all options so negotiation ends."""
    out = bytearray(); i = 0; reply = bytearray()
    while i < len(data):
        b = data[i]
        if b == IAC:
            if i + 1 >= len(data): break
            cmd = data[i+1]
            if cmd in (DO, DONT, WILL, WONT):
                if i + 2 >= len(data): break
                opt = data[i+2]
                # Refuse everything: DO->WONT, WILL->DONT
                if cmd == DO:   reply += bytes([IAC, WONT, opt])
                elif cmd == WILL: reply += bytes([IAC, DONT, opt])
                i += 3; continue
            elif cmd == SB:
                j = data.find(bytes([IAC, SE]), i)
                i = (j + 2) if j >= 0 else len(data); continue
            else:
                i += 2; continue
        out.append(b); i += 1
    if reply:
        try: sock.sendall(bytes(reply))
        except OSError: pass
    return bytes(out)

def run(host, cmd, timeout=25):
    s = socket.create_connection((host, PORT), timeout=8)
    s.settimeout(timeout)
    begin, end = "__TSW_BEGIN__", "__TSW_END__"
    time.sleep(0.4)
    try:  # drain the banner / initial negotiation
        s.recv(4096)
    except OSError:
        pass
    # Quiet the PTY: no echo, no prompt, so output is clean.
    s.sendall(b"stty -echo 2>/dev/null; PS1=''; PROMPT_COMMAND=''\n")
    time.sleep(0.3)
    try:
        s.recv(8192)
    except OSError:
        pass
    full = f'echo {begin}; {cmd}; echo {end}:$?\n'
    s.sendall(full.encode())
    buf = bytearray(); deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            chunk = s.recv(4096)
        except socket.timeout:
            break
        if not chunk:
            break
        buf += strip_iac(chunk, s)
        if end.encode() in buf:
            break
    s.close()
    text = buf.decode(errors="replace").replace("\r", "")
    # Keep only what's between the markers.
    m = re.search(re.escape(begin) + r"\n?(.*)" + re.escape(end) + r":(-?\d+)",
                  text, re.S)
    if m:
        body, rc = m.group(1), m.group(2)
        sys.stdout.write(body)
        if body and not body.endswith("\n"):
            sys.stdout.write("\n")
        return int(rc)
    sys.stdout.write(text)  # fallback: show raw
    return -1

if __name__ == "__main__":
    args = sys.argv[1:]
    host = os.environ.get("PANEL", DEFAULT_HOST)
    if args and args[0] == "--host":
        host = args[1]; args = args[2:]
    cmd = " ".join(args) if args else sys.stdin.read()
    if not cmd.strip():
        print("no command given", file=sys.stderr); sys.exit(2)
    sys.exit(run(host, cmd))
