import json
import os
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
TRIGGERS = REPO / "src" / "quickshell" / "singletons" / "system" / "UpdateTriggers.js"
ENGINE = REPO / "src" / "scripts" / "update" / "engine.py"
NODE = shutil.which("node")


def call_js(expr: str):
    source = TRIGGERS.read_text(encoding="utf-8").replace(".pragma library", "")
    script = source + "\nprocess.stdout.write(JSON.stringify(" + expr + "));\n"
    out = subprocess.run([NODE, "-e", script], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


@unittest.skipIf(NODE is None, "node is not available")
class UpdateTriggersTest(unittest.TestCase):
    def test_slept_between(self):
        self.assertTrue(call_js("sleptBetween(0, 240000, 180000)"))
        self.assertFalse(call_js("sleptBetween(0, 61000, 180000)"))
        self.assertFalse(call_js("sleptBetween(100000, 0, 180000)"))

    def test_came_online(self):
        for prev in ("none", "limited", "portal"):
            self.assertTrue(call_js(f'cameOnline("{prev}", "full")'), prev)
        for prev, nxt in (("full", "full"), ("", "full"), ("unknown", "full"), ("none", "limited")):
            self.assertFalse(call_js(f'cameOnline("{prev}", "{nxt}")'), (prev, nxt))

    def test_due_for_event_check(self):
        self.assertTrue(call_js("dueForEventCheck(200000, 0, 120000, true)"))
        self.assertFalse(call_js("dueForEventCheck(200000, 100000, 120000, true)"))
        self.assertTrue(call_js("dueForEventCheck(220000, 100000, 120000, true)"))

    def test_check_started_offline_does_not_hold_back_the_next_one(self):
        # Boot: the first check runs before Wi-Fi connects; the came-online check seconds later must still run.
        self.assertTrue(call_js("dueForEventCheck(200000, 194000, 120000, false)"))


class CheckDelayDefaultTest(unittest.TestCase):
    def run_delay(self, state: Path) -> int:
        env = {k: v for k, v in os.environ.items() if k != "FLUX_UPDATE_CHECK_INTERVAL"}
        out = subprocess.run(
            ["python3", "-I", str(ENGINE), "check", "--delay", "--state", str(state), "--base", str(state / "base")],
            capture_output=True, text=True, check=True, env=env,
        )
        return int(out.stdout.strip())

    def test_no_previous_check_is_due_now(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(self.run_delay(Path(tmp)), 0)

    def test_default_interval_is_fifteen_minutes(self):
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp)
            (state / "update").mkdir()
            (state / "update" / "last_check").write_text(str(time.time() - 300), encoding="utf-8")
            remaining = self.run_delay(state)
            self.assertGreaterEqual(remaining, 590000)
            self.assertLessEqual(remaining, 600000)


if __name__ == "__main__":
    unittest.main()
