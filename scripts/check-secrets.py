"""Scan tracked text or added index lines. Diagnostics contain locations only."""
from pathlib import Path
import os
import re
import subprocess
import sys

mode, *patterns = sys.argv[1:]
rules = [re.compile(os.fsencode(p)) for p in patterns]
git = ["git", "diff", "--cached", "--name-only", "--diff-filter=ACMR", "-z"] if mode == "staged" else ["git", "ls-files", "-z"]
paths = subprocess.check_output(git).split(b"\0")
found = False
for raw in filter(None, paths):
    path = Path(os.fsdecode(raw))
    if raw == b"check.sh":
        continue
    if mode == "staged":
        diff = subprocess.check_output(["git", "--literal-pathspecs", "diff", "--cached", "--no-ext-diff", "--no-textconv",
                                        "--no-color", "-U0", "--", raw])
        def additions():
            lineno = None
            for line in diff.splitlines():
                if line.startswith(b"@@ "):
                    lineno = int(re.match(rb"@@ -[0-9,]+ \+(\d+)", line)[1])
                elif lineno is not None and line.startswith(b"+"):
                    yield lineno, line[1:]
                    lineno += 1
        lines = additions()
    else:
        if path.is_symlink() or not path.is_file():
            continue
        content = path.read_bytes()
        if b"\0" in content[:8000]:
            continue
        lines = enumerate(content.splitlines(), 1)
    for lineno, line in lines:
        for index, rule in enumerate(rules, 1):
            if rule.search(line):
                print(f"{str(path)!r}:{lineno}: 隐私规则 {index}")
                found = True
                break
sys.exit(int(found))
