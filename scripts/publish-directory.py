"""Publish a prepared sibling directory atomically on Linux."""
import ctypes
import os
import sys

source, target = sys.argv[1:]
if os.path.islink(target):
    sys.exit(f"Refusing symlink destination: {target}")
if not os.path.exists(target):
    os.rename(source, target)
else:
    if not os.path.isdir(target):
        sys.exit(f"Expected a directory: {target}")
    # RENAME_EXCHANGE leaves the previous generation in the caller's staging area.
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.renameat2(-100, os.fsencode(source), -100, os.fsencode(target), 2):
        raise OSError(ctypes.get_errno(), os.strerror(ctypes.get_errno()), target)
