"""Capture client identities and send TERM only to the verified process via pidfd."""
import os
from pathlib import Path
import signal
import sys

mode, *excluded = sys.argv[1:]
for row in sys.stdin:
    fields = row.split()
    if len(fields) != (1 if mode == "capture" else 2):
        continue
    pid = fields[0]
    if not pid.isdecimal() or int(pid) < 2 or pid in excluded:
        continue
    proc = Path("/proc") / pid
    try:
        fd = os.pidfd_open(int(pid))
        try:
            if proc.stat().st_uid != os.getuid():
                continue
            start = (proc / "stat").read_text().rsplit(")", 1)[1].split()[19]
            if mode == "capture":
                print(pid, start)
            elif start == fields[1]:
                signal.pidfd_send_signal(fd, signal.SIGTERM)
        finally:
            os.close(fd)
    except (ProcessLookupError, FileNotFoundError, PermissionError):
        continue
