"""Count new EGL error lines; keep the byte offset and partial-line state between polls."""
import os
import sys

path, previous_inode, pos, total, matched, carry = sys.argv[1:]
pos, total = int(pos), int(total)
matched = matched == "1"
carry = bytes.fromhex(carry)
needle = b"eglDupNativeFence"
try:
    stream = open(path, "rb")
except FileNotFoundError:
    sys.exit()
with stream:
    st = os.fstat(stream.fileno())
    inode = f"{st.st_dev}:{st.st_ino}"
    if inode != previous_inode or pos > st.st_size:
        pos, matched, carry = 0, False, b""
    stream.seek(pos)
    while pos < st.st_size:
        chunk = stream.read(min(65536, st.st_size - pos))
        if not chunk:
            break
        pos += len(chunk)
        fragments = chunk.split(b"\n")
        for i, fragment in enumerate(fragments):
            if i:
                carry, matched = b"", False
            if not matched:
                data = carry + fragment
                matched = needle in data
                total += int(matched)
                carry = b"" if matched else data[-(len(needle) - 1):]
    print(inode, pos, total, int(matched), carry.hex())
