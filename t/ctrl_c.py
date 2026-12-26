# For t/tool.sh: runs `gelato sandbox` on a terminal of its own, in the
# project of the current directory, and types Ctrl-C.
#   python3 ctrl_c.py PORT
import os, pty, select, signal, sys, time


def session(name, wait_for):
    pid, fd = pty.fork()
    if pid == 0:
        os.execvp("gelato", ["gelato", "sandbox", "--port", sys.argv[1], "--host", "127.0.0.1"])
    seen, sent, end = b"", False, time.time() + 40
    while time.time() < end:
        if select.select([fd], [], [], 0.1)[0]:
            try:
                data = os.read(fd, 4096)
            except OSError:
                data = b""
            if not data:
                break
            seen += data
        if not sent and wait_for in seen:
            time.sleep(0.2)
            os.write(fd, b"\x03")
            sent, end = True, time.time() + 8
    done = 0
    for _ in range(20):
        done, _status = os.waitpid(pid, os.WNOHANG)
        if done:
            break
        time.sleep(0.1)
    print(name + ": " + ("never got there" if not sent else "ended" if done else "STILL RUNNING"))
    print(seen.decode(errors="replace")[-600:])
    if not done:
        os.kill(pid, signal.SIGTERM)
        os.waitpid(pid, 0)


session("serving", b"Press Ctrl+C")
# every module that uses it is compiled again
for path, _dirs, files in os.walk("lib"):
    for f in files:
        os.utime(os.path.join(path, f))
session("building", b"compile")
