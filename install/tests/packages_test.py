#!/usr/bin/env python3
import importlib.util
import json
import os
import stat
import subprocess
import sys
import tempfile
import textwrap
import time
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / "src" / "scripts" / "packages" / "packages.py"

spec = importlib.util.spec_from_file_location("packages", SCRIPT)
packages = importlib.util.module_from_spec(spec)
spec.loader.exec_module(packages)

# A throwaway value that only the fake sudo below knows about.
TEST_SECRET = "fixture-pass-91c3"

PACMAN_SS = textwrap.dedent("""\
    extra/cowsay 3.8.4-1 [installed]
        Configurable talking cow (and a bit more)
    extra/xcowsay 1.6-2
        Displays a cute cow and message on your desktop
    extra/ponysay 3.0.3-5 (fun) [installed: 3.0.2-1]
        cowsay reimplementation for ponies
""")

YAY_SSA = textwrap.dedent("""\
    aur/python-cowpy 1.1.5-1 (+0 0.00) [1440d18h]
        A cowsay clone for python in one file.
    aur/cowsay-bin 1.0-1 (+12 0.40) [10d1h] (Installed: 0.9-1)
        Prebuilt cowsay
    aur/old-cow 0.1-1 (+3 0.01) (Out-of-date: 2020-01-01) (Orphaned)
        An old cow
""")

PARU_SSA = textwrap.dedent("""\
    aur/paru 2.0.4-1 [+2187 ~11.48] [Installed]
        Feature packed AUR helper
""")


class ParseTest(unittest.TestCase):
    def test_pacman_output(self):
        res = packages.parse_search(PACMAN_SS, "repo")
        self.assertEqual([r["name"] for r in res], ["cowsay", "xcowsay", "ponysay"])
        self.assertEqual(res[0]["repo"], "extra")
        self.assertEqual(res[0]["version"], "3.8.4-1")
        self.assertTrue(res[0]["installed"])
        self.assertFalse(res[1]["installed"])
        self.assertEqual(res[2]["installedVersion"], "3.0.2-1")
        self.assertEqual(res[1]["description"], "Displays a cute cow and message on your desktop")

    def test_yay_output(self):
        res = packages.parse_search(YAY_SSA, "aur")
        self.assertEqual(res[0]["source"], "aur")
        self.assertFalse(res[0]["installed"])
        self.assertTrue(res[1]["installed"])
        self.assertEqual(res[1]["votes"], 12)
        self.assertTrue(res[2]["outOfDate"])

    def test_paru_output(self):
        res = packages.parse_search(PARU_SSA, "aur")
        self.assertTrue(res[0]["installed"])
        self.assertEqual(res[0]["votes"], 2187)

    def test_colour_is_stripped(self):
        res = packages.parse_search("\x1b[1;35maur/\x1b[0mfoo 1-1\n    bar\n", "aur")
        self.assertEqual(res[0]["name"], "foo")

    def test_rank_puts_exact_names_first(self):
        res = packages.rank(packages.parse_search(YAY_SSA + PARU_SSA, "aur"), ["cowsay"])
        self.assertEqual(res[0]["name"], "cowsay-bin")
        res = packages.rank(packages.parse_search(PACMAN_SS, "repo"), ["cowsay"])
        self.assertEqual(res[0]["name"], "cowsay")

    def test_regex_terms_are_escaped(self):
        self.assertEqual(packages.escape_ere("c++"), "c\\+\\+")
        self.assertEqual(packages.escape_ere("qt6-base"), "qt6-base")

    def test_short_query(self):
        self.assertEqual(packages.search("repo", ["a"])["error"], "short_query")


class InstallCommandTest(unittest.TestCase):
    def test_repo(self):
        self.assertEqual(
            packages.install_command("repo", "extra/cowsay"),
            ["sudo", "pacman", "-S", "--noconfirm", "--", "extra/cowsay"])

    def test_rejects_bad_names(self):
        for bad in ("-Syu", "--overwrite=*", "foo;rm", "a b", "../x", "x/y/z", ""):
            self.assertIsNone(packages.install_command("repo", bad), bad)
            self.assertIsNone(packages.install_command("aur", bad), bad)
        self.assertIsNone(packages.install_command("nope", "cowsay"))


class FakeSystem:
    """A PATH with a fake sudo (reads from the tty, echo off) and pacman."""

    def __init__(self, root: Path):
        self.bin = root / "bin"
        self.bin.mkdir()
        self._write("sudo", f"""\
            #!/bin/bash
            for try in 1 2 3; do
                printf '%s' "${{SUDO_PROMPT/\\%p/$USER}}" > /dev/tty
                IFS= read -rs pw < /dev/tty || exit 1
                printf '\\n' > /dev/tty
                if [ "$pw" = "{TEST_SECRET}" ]; then
                    exec "$@"
                fi
                echo "Sorry, try again."
            done
            echo "sudo: 3 incorrect password attempts"
            exit 1
            """)
        self._write("pacman", """\
            #!/bin/bash
            echo "fake pacman $*"
            printf 'downloading  10%%\\rdownloading 100%%\\n'
            printf '\\033[1;32mdone\\033[0m\\n'
            """)

    def _write(self, name, body):
        p = self.bin / name
        p.write_text(textwrap.dedent(body))
        p.chmod(p.stat().st_mode | stat.S_IXUSR)

    def env(self):
        env = dict(os.environ)
        env["PATH"] = f"{self.bin}:{env.get('PATH', '')}"
        return env


class InstallFlowTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.fake = FakeSystem(Path(self.tmp.name))

    def tearDown(self):
        self.tmp.cleanup()

    def _start(self):
        return subprocess.Popen(
            [sys.executable, "-I", str(SCRIPT), "install", "--cols", "80", "repo", "extra/cowsay"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            env=self.fake.env())

    def _next(self, proc, pred, timeout=10):
        seen = []
        deadline = time.time() + timeout
        while time.time() < deadline:
            line = proc.stdout.readline()
            if not line:
                break
            ev = json.loads(line)
            seen.append(ev)
            if pred(ev):
                return ev, seen
        self.fail(f"event not seen; got {seen}")

    def _send(self, proc, text):
        proc.stdin.write(text.encode() + b"\n")
        proc.stdin.flush()

    def test_password_flow(self):
        proc = self._start()
        out = []
        try:
            ev, seen = self._next(proc, lambda e: e["t"] == "prompt" and e["on"])
            out += seen
            self.assertFalse(ev["retry"])

            self._send(proc, "Pwrong-one")
            ev, seen = self._next(proc, lambda e: e["t"] == "prompt" and e["on"])
            out += seen
            self.assertTrue(ev["retry"], "a wrong password should be flagged as a retry")

            self._send(proc, "P" + TEST_SECRET)
            ev, seen = self._next(proc, lambda e: e["t"] == "exit")
            out += seen
            self.assertEqual(ev["code"], 0)

        finally:
            rest, err = proc.communicate(timeout=10)
        raw = json.dumps(out) + rest.decode() + err.decode()
        self.assertNotIn(TEST_SECRET, raw)
        self.assertNotIn("wrong-one", raw)
        lines = [e["d"] for e in out if e["t"] == "line"]
        self.assertIn("fake pacman -S --noconfirm -- extra/cowsay", lines)
        self.assertIn("downloading 100%", lines)
        self.assertIn("done", lines)
        self.assertEqual(proc.returncode, 0)

    def test_password_refused_without_prompt(self):
        fake_pacman = self.fake.bin / "pacman"
        fake_pacman.write_text("#!/bin/bash\nsleep 1\necho hi\n")
        (self.fake.bin / "sudo").write_text('#!/bin/bash\nexec "$@"\n')
        proc = self._start()
        try:
            self._next(proc, lambda e: e["t"] == "line" and e["d"].startswith("$ "))
            self._send(proc, "P" + TEST_SECRET)
            self._next(proc, lambda e: e["t"] == "refused")
            ev, seen = self._next(proc, lambda e: e["t"] == "exit")
            self.assertEqual(ev["code"], 0)
        finally:
            rest, err = proc.communicate(timeout=10)
        self.assertNotIn(TEST_SECRET, rest.decode() + err.decode())

    def test_cancel(self):
        proc = self._start()
        try:
            self._next(proc, lambda e: e["t"] == "prompt" and e["on"])
            self._send(proc, "C")
            ev, _ = self._next(proc, lambda e: e["t"] == "exit")
            self.assertNotEqual(ev["code"], 0)
        finally:
            proc.communicate(timeout=10)

    def test_invalid_package(self):
        res = subprocess.run(
            [sys.executable, "-I", str(SCRIPT), "install", "repo", "-Syu"],
            capture_output=True, text=True, env=self.fake.env(), timeout=10)
        events = [json.loads(l) for l in res.stdout.splitlines()]
        self.assertEqual(events[-1], {"t": "exit", "code": 2})


if __name__ == "__main__":
    unittest.main()
