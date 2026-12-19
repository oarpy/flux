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

    def test_bento_follows_the_style_key(self):
        self.assertIn('String(config.style || "").trim().toLowerCase() === "bento"', self.qml)
        for role in ("BentoGround", "BentoTile", "BentoActive", "BentoOnActive", "BentoSubtext",
                     "BentoAccentBlock", "BentoBlock2"):
            self.assertIn(f'themeColor("{role}"', self.qml, role)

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
        self.assertIn("root.sddmSync(", qml)

    def test_static_preset_syncs_on_wallpaper_change(self):
        # On a static preset generate() returns before running matugen, so no
        # palette run would carry the new wallpaper to the login screen.
        qml = MATUGEN_QML.read_text(encoding="utf-8")
        body = qml[qml.index("    function generate(imagePath"):qml.index("    function _startImageGenerate")]
        guard = body.index("if (!root.isMatugenTheme())")
        branch = body[guard:body.index("}", guard)]
        self.assertIn("root.sddmSync(cleanPath", branch)
        self.assertLess(body.index("let cleanPath"), guard)


class SharedFolderTest(unittest.TestCase):
    def test_parent_folder_is_readable_whatever_the_umask(self):
        for rel in ("install/modules/deploy.sh", "src/scripts/update/migrations/0004-sddm-follows-flux.sh"):
            text = (REPO / rel).read_text(encoding="utf-8")
            self.assertIn('sudo install -d -m 755 "${sddm_sync_dir%/*}"' if "deploy" in rel else 'sudo install -d -m 755 "${sync_dir%/*}"', text, rel)
        docs = (REPO / "docs/installation/installation.md").read_text(encoding="utf-8")
        self.assertIn("sudo install -d -m 755 /var/lib/flux\n", docs)


if __name__ == "__main__":
    unittest.main()
