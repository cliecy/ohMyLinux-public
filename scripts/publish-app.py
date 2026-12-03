"""Commit the application and its desktop integration under the caller's install lock."""
import os
from contextlib import ExitStack
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

new, target, *paths = map(Path, sys.argv[1:])
exchange = [sys.executable, str(Path(__file__).with_name("publish-directory.py"))]
with ExitStack() as staging, ExitStack() as rollback:
    ready = []
    for source, destination in zip(paths[::2], paths[1::2]):
        tmp = Path(staging.enter_context(TemporaryDirectory(dir=destination.parent)))
        shutil.copy2(source, tmp / "new")
        if destination.is_symlink():
            sys.exit(f"保留已有软链接: {destination}")
        if destination.exists():
            os.link(destination, tmp / "old")
        ready.append((tmp, destination))
    existed = target.exists()
    subprocess.run([*exchange, new, target], check=True)
    if existed:
        rollback.callback(subprocess.run, [*exchange, new, target], check=True)
    else:
        rollback.callback(os.rename, target, new)
    for tmp, destination in ready:
        os.replace(tmp / "new", destination)
        if (tmp / "old").exists():
            rollback.callback(os.replace, tmp / "old", destination)
        else:
            rollback.callback(destination.unlink)
    rollback.pop_all()
