#!/usr/bin/env python3
"""The login screen takes the wallpaper and palette Flux writes with sddm_sync.py."""
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / "src" / "scripts" / "theming" / "sddm_sync.py"

# A 1x1 PNG, enough for ImageMagick and for a plain copy.
PNG = bytes.fromhex(
    "89504e470d0a1a0a0000000d4948445200000001000000010806000000"
    "1f15c4890000000d49444154789c6360f8cfc0f01f0005000201e2"
    "21bc330000000049454e44ae426082"
)


def load():
    spec = importlib.util.spec_from_file_location("sddm_sync", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def entry(dark, light=None):
    light = light or dark
    return {"dark": {"color": dark}, "light": {"color": light}, "default": {"color": dark}}


def matugen_palette():
    return {
        "mode": "dark",
        "colors": {
            "on_surface": entry("#e8e0ee", "#1d1a22"),
            "primary": entry("#d0bcff", "#6750a4"),
            "surface_container": entry("#211f26", "#f3edf7"),
            "surface_container_high": entry("#2b2930", "#ece6f0"),
            "surface_container_highest": entry("#36343b", "#e6e0e9"),
            "on_primary": entry("#381e72", "#ffffff"),
            "error": entry("#f2b8b5", "#b3261e"),
            "surface_container_lowest": entry("#0f0d13", "#ffffff"),
            "surface": entry("#141218", "#fef7ff"),
            "on_surface_variant": entry("#cac4d0", "#49454f"),
            "primary_container": entry("#4f378b", "#eaddff"),
            "secondary_container": entry("#4a4458", "#e8def8"),
        },
    }


def static_palette():
    # What Matugen.generateFromStatic writes: every mode holds the same colour, as "hex" and "color".
    colors = {}
    for name, val in {
        "on_surface": "#cdd6f4", "primary": "#89b4fa", "surface_container": "#313244",
        "surface_container_high": "#45475a", "surface_container_highest": "#585b70",
        "on_primary": "#11111b", "error": "#f38ba8",
    }.items():
        colors[name] = {m: {"hex": val, "color": val} for m in ("default", "dark", "light")}
    return {"colors": colors, "mode": "dark"}


class Base(unittest.TestCase):
    def setUp(self):
        self.mod = load()
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.target = self.tmp / "sddm"
        self.target.mkdir()
        self.image = self.tmp / "wall.png"
        self.image.write_bytes(PNG)
        self.palette = self.tmp / "palette.json"
        self.palette.write_text(json.dumps(matugen_palette()))


class RolesTest(Base):
    def test_roles_from_matugen_palette(self):
        dark = self.mod.palette_roles(matugen_palette(), "dark")
        light = self.mod.palette_roles(matugen_palette(), "light")
        self.assertEqual(dark["Accent"], "#d0bcff")
        self.assertEqual(light["Accent"], "#6750a4")
        self.assertEqual(dark["Text"], "#e8e0ee")
        self.assertEqual(light["OnAccent"], "#ffffff")
        self.assertEqual(dark["SurfaceHighest"], "#36343b")
        self.assertEqual(dark["SurfaceGlass"], "#E6211f26")
        self.assertEqual(light["SurfaceGlass"], "#EBf3edf7")
        for key in ("Text", "Accent", "AccentSoft", "Surface", "SurfaceHigh", "SurfaceHighest", "OnAccent", "Error"):
            self.assertRegex(dark[key], r"^#[0-9a-fA-F]{6}$")

    def test_accent_soft_leans_towards_surface(self):
        dark = self.mod.palette_roles(matugen_palette(), "dark")
        # primary d0bcff blended 15% towards surface_container 211f26
        self.assertEqual(dark["AccentSoft"].lower(), "#b6a4de")

    def test_roles_static_palette(self):
        dark = self.mod.palette_roles(static_palette(), "dark")
        light = self.mod.palette_roles(static_palette(), "light")
        self.assertEqual(dark["Accent"], "#89b4fa")
        self.assertEqual(light["Accent"], "#89b4fa")

    def test_missing_role_returns_none(self):
        pal = matugen_palette()
        del pal["colors"]["primary"]
        self.assertIsNone(self.mod.palette_roles(pal, "dark"))

    def test_bad_colour_returns_none(self):
        pal = matugen_palette()
        pal["colors"]["primary"]["dark"]["color"] = "red; rm -rf"
        self.assertIsNone(self.mod.palette_roles(pal, "dark"))


class StyleTest(Base):
    def test_bento_roles_follow_theme_backend(self):
        dark = self.mod.bento_roles(matugen_palette(), "dark")
        light = self.mod.bento_roles(matugen_palette(), "light")
        # The darker surface is the ground; dark mode marks active things with the primary, light with ink.
        self.assertEqual(dark["Ground"], "#0f0d13")
        self.assertEqual(dark["Tile"], "#211f26")
        self.assertEqual(dark["Active"], "#d0bcff")
        self.assertEqual(light["Ground"], "#f3edf7")
        self.assertEqual(light["Tile"], "#ffffff")
        self.assertEqual(light["Active"], "#1d1a22")
        self.assertEqual(light["OnActive"], "#fef7ff")

    def test_bento_roles_are_optional(self):
        self.assertIsNone(self.mod.bento_roles(static_palette(), "dark"))
        self.assertIsNotNone(self.mod.palette_roles(static_palette(), "dark"))

    def test_read_style(self):
        settings = self.tmp / "settings.json"
        self.assertEqual(self.mod.read_style(settings), "classic")
        settings.write_text(json.dumps({"theme": {"style": "bento"}}))
        self.assertEqual(self.mod.read_style(settings), "bento")
        settings.write_text(json.dumps({"theme": {"style": "fancy"}}))
        self.assertEqual(self.mod.read_style(settings), "classic")
        settings.write_text("{not json")
        self.assertEqual(self.mod.read_style(settings), "classic")


class SyncTest(Base):
    def test_sync_writes_conf_and_background(self):
        self.assertTrue(self.mod.sync(self.image, self.palette, "light", self.target))
        conf = (self.target / "theme.conf.user").read_text()
        self.assertTrue(conf.startswith("[General]\n"))
        self.assertIn('mode="light"\n', conf)
        self.assertIn(f'background="{self.target}/background.jpg"\n', conf)
        self.assertIn('darkAccent="#d0bcff"\n', conf)
        self.assertIn('lightAccent="#6750a4"\n', conf)
        self.assertIn('darkSurfaceGlass="#E6211f26"\n', conf)
        self.assertIn('style="classic"\n', conf)
        self.assertIn('darkBentoGround="#0f0d13"\n', conf)
        self.assertIn('lightBentoActive="#1d1a22"\n', conf)
        bg = self.target / "background.jpg"
        self.assertTrue(bg.is_file() and bg.stat().st_size > 0)
        self.assertEqual(oct(bg.stat().st_mode & 0o777), "0o644")
        self.assertEqual(oct((self.target / "theme.conf.user").stat().st_mode & 0o777), "0o644")

    def test_sync_writes_style(self):
        self.mod.sync(self.image, self.palette, "dark", self.target, "bento")
        self.assertIn('style="bento"\n', (self.target / "theme.conf.user").read_text())
        self.mod.sync(self.image, self.palette, "dark", self.target, "other")
        self.assertIn('style="classic"\n', (self.target / "theme.conf.user").read_text())

    def test_static_palette_syncs_without_bento_roles(self):
        self.palette.write_text(json.dumps(static_palette()))
        self.assertTrue(self.mod.sync(self.image, self.palette, "dark", self.target, "bento"))
        conf = (self.target / "theme.conf.user").read_text()
        self.assertIn('style="bento"\n', conf)
        self.assertNotIn("Bento", conf)

    def test_unknown_mode_is_dark(self):
        self.mod.sync(self.image, self.palette, "auto", self.target)
        self.assertIn('mode="dark"\n', (self.target / "theme.conf.user").read_text())

    def test_sync_noop_when_target_missing(self):
        missing = self.tmp / "nope"
        self.assertFalse(self.mod.sync(self.image, self.palette, "dark", missing))
        self.assertFalse(missing.exists())

    @unittest.skipIf(os.geteuid() == 0, "root writes anywhere")
    def test_sync_noop_when_target_unwritable(self):
        os.chmod(self.target, 0o555)
        self.addCleanup(os.chmod, self.target, 0o755)
        self.assertFalse(self.mod.sync(self.image, self.palette, "dark", self.target))
        self.assertEqual(list(self.target.iterdir()), [])

    def test_sync_noop_when_image_missing(self):
        self.assertFalse(self.mod.sync(self.tmp / "gone.png", self.palette, "dark", self.target))
        self.assertFalse((self.target / "theme.conf.user").exists())

    def test_sync_skips_reencode_when_image_unchanged(self):
        self.mod.sync(self.image, self.palette, "dark", self.target)
        bg = self.target / "background.jpg"
        os.utime(bg, ns=(1, 1))
        self.mod.sync(self.image, self.palette, "light", self.target)
        self.assertEqual(bg.stat().st_mtime_ns, 1)
        self.assertIn('mode="light"\n', (self.target / "theme.conf.user").read_text())

    def test_sync_reencodes_new_image(self):
        self.mod.sync(self.image, self.palette, "dark", self.target)
        bg = self.target / "background.jpg"
        os.utime(bg, ns=(1, 1))
        other = self.tmp / "other.png"
        other.write_bytes(PNG)
        self.mod.sync(other, self.palette, "dark", self.target)
        self.assertNotEqual(bg.stat().st_mtime_ns, 1)

    def test_sync_without_imagemagick_copies(self):
        old = os.environ.get("PATH", "")
        os.environ["PATH"] = str(self.tmp / "empty-bin")
        self.addCleanup(os.environ.__setitem__, "PATH", old)
        self.assertTrue(self.mod.sync(self.image, self.palette, "dark", self.target))
        self.assertEqual((self.target / "background.jpg").read_bytes(), PNG)


class CliTest(Base):
    def run_cli(self, *args):
        env = dict(os.environ, FLUX_SDDM_DIR=str(self.target), QS_SETTINGS=str(self.tmp / "settings.json"))
        return subprocess.run([sys.executable, str(SCRIPT), *args], env=env, capture_output=True, text=True)

    def test_cli_syncs_into_flux_sddm_dir(self):
        proc = self.run_cli(str(self.image), str(self.palette), "dark")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertTrue((self.target / "theme.conf.user").is_file())

    def test_cli_never_fails_on_bad_palette(self):
        self.palette.write_text("{not json")
        proc = self.run_cli(str(self.image), str(self.palette), "dark")
        self.assertEqual(proc.returncode, 0)
        self.assertFalse((self.target / "theme.conf.user").exists())

    def test_cli_reads_style_from_settings(self):
        (self.tmp / "settings.json").write_text(json.dumps({"theme": {"style": "bento"}}))
        self.run_cli(str(self.image), str(self.palette), "dark")
        self.assertIn('style="bento"\n', (self.target / "theme.conf.user").read_text())

    def test_cli_style_argument_wins(self):
        (self.tmp / "settings.json").write_text(json.dumps({"theme": {"style": "bento"}}))
        self.run_cli(str(self.image), str(self.palette), "dark", "classic")
        self.assertIn('style="classic"\n', (self.target / "theme.conf.user").read_text())

    def test_cli_usage(self):
        self.assertEqual(self.run_cli("only-one").returncode, 2)


if __name__ == "__main__":
    unittest.main()
