"""Linux regression fixtures. All writes go to a disposable home or Git repository."""
import concurrent.futures
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class Audit(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = Path(self.tmp.name)
        self.env = {**os.environ, "HOME": str(self.home), "XDG_CONFIG_HOME": str(self.home / "conf"),
                    "XDG_DATA_HOME": str(self.home / "data"), "GIT_CONFIG_NOSYSTEM": "1"}

    def cmd(self, *args, ok=True, cwd=None):
        proc = subprocess.run(args, env=self.env, cwd=cwd or self.home, text=True, capture_output=True)
        self.assertEqual(proc.returncode == 0, ok, (args, proc.stdout, proc.stderr))
        return proc.stdout + proc.stderr

    def portable(self, *args, **kwargs):
        return self.cmd(ROOT / "user-apps/bin/portable-install", *args, **kwargs)

    def test_move_preserves_bad_source_and_foreign_command(self):
        src = self.home / "unpacked"
        src.mkdir()
        self.portable("--move", src, "demo", ok=False)
        self.assertTrue(src.exists())
        sentinel = self.home / "existing"
        sentinel.write_text("keep")
        wrapper = self.home / ".local/bin/demo"
        wrapper.symlink_to(sentinel)
        self.portable("--move", src, "demo", ok=False)
        self.assertEqual(sentinel.read_text(), "keep")
        self.assertTrue(wrapper.is_symlink())

    def test_parallel_install_and_sparse_metadata(self):
        def install(slug):
            src = self.home / slug
            resources = src / "resources"
            resources.mkdir(parents=True)
            exe = src / slug
            exe.touch(mode=0o755)
            body = json.dumps({"productName": "Example", "version": "1.2"}).encode()
            header = json.dumps({"files": {"package.json": {"offset": "0", "size": len(body)}}}).encode()
            (resources / "app.asar").write_bytes(struct.pack("<IIII", 4, len(header)+8, 0, len(header))+header+body)
            self.portable("--move", src, slug)
            self.assertFalse(src.exists())
        with concurrent.futures.ThreadPoolExecutor() as executor:
            list(executor.map(install, ["first", "second"]))
        manifest = self.home / ".local/opt/manifest.tsv"
        self.assertEqual(manifest.read_text().splitlines(), [f"{s}\tExample\t1.2\t-" for s in ("first", "second")])
        app = self.home / ".local/opt/first"
        self.portable("--move", app, "first")
        self.assertTrue((app / "first").is_file())


    def test_live_repo_preserves_local_changes(self):
        src, dst = self.home / "checkout", self.home / "existing"
        src.mkdir()
        dst.mkdir()
        (src / "flake.nix").touch()
        (dst / "untracked").write_text("important")
        helper = ROOT / "scripts/stage-live-repo.sh"
        self.cmd("bash", helper, src, dst)
        self.assertTrue((dst / "flake.nix").exists())
        saved, = self.home.glob("existing.previous.*/ohMyLinux")
        self.assertEqual((saved / "untracked").read_text(), "important")
        alias = self.home / "alias"
        alias.symlink_to(dst)
        self.cmd("bash", helper, dst, alias)
        self.assertTrue(alias.is_symlink())

    def test_module_arguments_and_user_links(self):
        for script in ROOT.glob("*/install.sh"):
            self.cmd(script, "--help")
            self.cmd(script, "--bad-option", ok=False)
        self.assertEqual(list(self.home.iterdir()), [])
        self.cmd(ROOT / "gaming-mode/install.sh", "--user-only")
        self.assertTrue((self.home / "conf/gamescope-session-plus/sessions.d/steam").is_symlink())


    def test_backup_generations_and_secrets(self):
        if not Path("/etc/NIXOS").exists():
            self.skipTest("NixOS inventory fixture")
        repo = self.home / "repo"
        repo.mkdir()
        (repo / "extras").mkdir()
        shutil.copy(ROOT / "extras/backup.sh", repo / "extras")
        (repo / "scripts").mkdir()
        shutil.copy(ROOT / "scripts/publish-directory.py", repo / "scripts")
        bins = self.home / "bin"
        bins.mkdir()
        self.env["PATH"] = str(bins) + ":" + self.env["PATH"]
        def mock(name, body):
            script = bins / name
            script.write_text("#!/usr/bin/env bash\n" + body + "\n")
            script.chmod(0o755)
        mock("pgrep", "exit 1")
        mock("nix-store", "echo fixture-store")
        mock("nixos-version", 'echo "{}"')
        mock("dconf", 'echo "[/]"; echo "appearance=true"')
        mock("code", "exit 0")
        conf = self.home / ".config"
        source = self.home / "original"
        source.mkdir()
        conf.mkdir()
        (conf / "systemd").symlink_to(source)
        (source / "private.service").write_text("private-fixture-value")
        (conf / "environment.d").mkdir()
        (conf / "environment.d/90-fcitx5.conf").write_text("XMODIFIERS=@im=fcitx\nPRIVATE=private-fixture-value\n")
        db = self.home / "data/fcitx5/rime/fixture.userdb"
        db.mkdir(parents=True)
        (db / "old.ldb").touch()
        self.cmd("./extras/backup.sh", cwd=repo)
        target = self.home / "ohmylinux-backup"
        (db / "old.ldb").unlink()
        (db / "new.ldb").touch()
        self.cmd("./extras/backup.sh", cwd=repo)
        self.assertFalse((target / "rime/fixture.userdb/old.ldb").exists())
        self.assertTrue((target / "rime/fixture.userdb/new.ldb").exists())
        self.assertEqual((source / "private.service").read_text(), "private-fixture-value")
        self.assertFalse((target / "config/systemd").exists())
        self.assertNotIn("private-fixture-value", (target / "config/environment.d/90-fcitx5.conf").read_text())
        mock("nix-store", "exit 1")
        self.cmd("./extras/backup.sh", cwd=repo, ok=False)
        self.assertTrue((target / "rime/fixture.userdb/new.ldb").exists())

    def test_failed_pack_leaves_hashes_and_archives(self):
        repo = self.home / "repo"
        self.cmd("git", "clone", "--quiet", "--no-hardlinks", ROOT, repo)
        dist = repo / "dist"
        dist.mkdir()
        names = ["ohMyLinux.tar.xz.sha256", "ohMyLinux.tar.xz"]
        for name in names:
            (dist / name).write_text("previous")
        bins = self.home / "bin"
        bins.mkdir()
        mock = bins / "xz"
        mock.write_text("#!/usr/bin/env bash\nexit 1\n")
        mock.chmod(0o755)
        # Exercise the compression failure without acquiring any application packages.
        self.env["PATH"] = str(bins) + ":" + self.env["PATH"]
        self.cmd("./extras/pack-usb.sh", cwd=repo, ok=False)
        self.assertTrue(all((dist / name).read_text() == "previous" for name in names))

    def test_log_growth_rotation_and_truncation(self):
        path = self.home / "log"
        state = ["", "0", "0", "0", ""]
        def sample(expected):
            result = self.cmd(sys.executable, ROOT / "hyprland/lib/watchdog-log.py", path, *state)
            state[:] = result.rstrip("\n").split(" ")
            self.assertEqual(int(state[2]), expected)
        path.write_bytes(b"eglDupNat")
        sample(0)
        with path.open("ab") as f:
            f.write(b"iveFence eglDupNativeFence\n")
        sample(1)
        sample(1)
        path.write_bytes(b"eglDupNativeFence\n")
        sample(2)
        path.rename(self.home / "old")
        path.write_bytes(b"eglDupNativeFence\n")
        sample(3)

    def test_watchdog_skips_reused_pid(self):
        with subprocess.Popen(["sleep", "60"]) as child:
            try:
                tool = [sys.executable, ROOT / "hyprland/lib/watchdog-pids.py"]
                capture = subprocess.check_output([*tool, "capture"], input=f"{child.pid}\n", text=True).split()
                self.assertEqual(len(capture), 2)
                subprocess.run([*tool, "signal"], input=f"{child.pid} 0\n", text=True, check=True)
                self.assertIsNone(child.poll())
            finally:
                child.terminate()

    def test_empty_unsafe_or_valid_session_properties(self):
        helper = ROOT / "session-switch/system/usr/local/sbin/ohmylinux-session-switch"
        code = helper.read_text().split("active_unlocked_seat0_session() {", 1)[1].split("\n}", 1)[0]
        function = "active_unlocked_seat0_session() {" + code + "\n}\n"
        for locked, expected in [("no", True), ("yes", False), ("", False)]:
            self.env["LOCKED"] = locked
            self.cmd("bash", "-c", function + """
id() { echo 98981; }
pgrep() { return 1; }
loginctl() {
  case "$1:$4" in
    list-sessions:) echo "8 98981 fixture seat0 tty2" ;;
    show-session:Type) echo wayland ;;
    show-session:Active) echo yes ;;
    show-session:State) echo active ;;
    show-session:LockedHint) echo "$LOCKED" ;;
  esac
}
active_unlocked_seat0_session fixture
""", ok=expected)



    def test_index_and_redaction(self):
        self.cmd("git", "init", "-q")
        scripts = self.home / "scripts"
        scripts.mkdir()
        for src in (ROOT / "check.sh", ROOT / "scripts/check-secrets.py"):
            shutil.copy(src, self.home / src.relative_to(ROOT))
        (self.home / "target").write_text("allowed")
        (self.home / "link").symlink_to("target")
        self.cmd("git", "add", ".")
        self.cmd("git", "-c", "user.name=fixture", "-c", "user.email=test@example.invalid", "commit", "-qm", "fixture")
        self.cmd("git", "rm", "--cached", "target")
        out = self.cmd("./check.sh", "--staged", ok=False)
        self.assertIn("断链：link", out)
        self.cmd("git", "add", "target")
        token = "gh" + "p_" + "A" * 36
        (self.home / "sample").write_text(token+"\n")
        self.cmd("git", "add", "sample")
        for flags in [(), ("--staged",)]:
            out = self.cmd("./check.sh", *flags, ok=False)
            self.assertIn("sample", out)
            self.assertNotIn(token, out)

if __name__ == "__main__":
    unittest.main(verbosity=2)
