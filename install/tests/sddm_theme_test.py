#!/usr/bin/env python3
"""The SDDM theme reads what sddm_sync.py writes, and Flux runs the sync."""
import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
MAIN_QML = REPO / "config" / "sddm" / "themes" / "material-you" / "Main.qml"
MATUGEN_QML = REPO / "src" / "quickshell" / "singletons" / "theme" / "Matugen.qml"

ROLES = ("Text", "Accent", "AccentSoft", "SurfaceGlass", "Surface", "SurfaceHigh",
         "SurfaceHighest", "OnAccent", "Error")


class ThemeTest(unittest.TestCase):
    def setUp(self):
        self.qml = MAIN_QML.read_text(encoding="utf-8")

    def test_every_role_is_read_from_config(self):
        for role in ROLES:
            self.assertIn(f'themeColor("{role}"', self.qml, role)

    def test_no_colour_is_hard_coded_without_fallback(self):
        block = re.findall(r"readonly property color c\w+:.*", self.qml)
        self.assertTrue(block)
        for line in block:
            self.assertIn("themeColor(", line, line)

    def test_colours_are_validated(self):
        self.assertIn("^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$", self.qml)

    def test_background_comes_from_config_with_fallback(self):
        self.assertIn("config.background", self.qml)
        self.assertIn('"bg_dark.jpg"', self.qml)
        self.assertIn('"bg.jpg"', self.qml)
        self.assertIn("fluxBackgroundFailed = true", self.qml)


class MatugenHookTest(unittest.TestCase):
    def test_matugen_runs_sddm_sync(self):
        qml = MATUGEN_QML.read_text(encoding="utf-8")
        self.assertIn("sddm_sync.py", qml)
        self.assertIn("sddmSyncProcess", qml)
        self.assertRegex(qml, r"sddmSync\w*\(\)")


if __name__ == "__main__":
    unittest.main()
