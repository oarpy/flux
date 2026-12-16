#!/usr/bin/env python3
import importlib.util
import json
import os
import stat
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / "src" / "scripts" / "display" / "monitors.py"

spec = importlib.util.spec_from_file_location("monitors", SCRIPT)
monitors = importlib.util.module_from_spec(spec)
spec.loader.exec_module(monitors)

# Trimmed from a real `hyprctl monitors all -j` on Hyprland 0.57.
HYPR_MONITOR = {
    "id": 0,
    "name": "DP-4",
    "description": "Samsung Electric Company Odyssey G70NC H1AK500000",
    "make": "Samsung Electric Company",
    "model": "Odyssey G70NC",
    "serial": "H1AK500000",
    "width": 3840,
    "height": 2160,
    "physicalWidth": 950,
    "physicalHeight": 540,
    "refreshRate": 120.00000,
    "x": 0,
    "y": 0,
    "scale": 1,
    "transform": 0,
    "focused": True,
    "dpmsStatus": True,
    "vrr": False,
    "disabled": False,
    "currentFormat": "XRGB8888",
    "mirrorOf": "none",
    "availableModes": [
        "3840x2160@120.00Hz", "3840x2160@60.00Hz", "3840x2160@143.99Hz",
        "3840x2160@120.00Hz", "3840x2160@119.88Hz", "3840x2160@60.00Hz",
        "3840x2160@59.94Hz", "3840x2160@30.00Hz", "3840x2160@29.97Hz",
        "2560x1440@143.97Hz", "2560x1440@120.00Hz", "2560x1440@59.95Hz",
        "1920x1080@143.98Hz", "1920x1080@120.00Hz", "1920x1080@120.00Hz",
        "1920x1080@119.88Hz", "1920x1080@60.00Hz", "1920x1080@59.94Hz",
        "1280x1024@60.02Hz", "640x480@60.00Hz", "640x480@59.94Hz",
    ],
    "colorManagementPreset": "srgb",
    "sdrBrightness": 1,
    "sdrSaturation": 1,
    "hardwareDetails": {
        "backend": "drm",
        "hdr": True,
        "chroma": True,
        "bt2020": True,
        "vrrCapable": True,
    },
}


class UniqueModesTest(unittest.TestCase):
    def test_drops_repeated_rates_and_sorts(self):
        modes = monitors.unique_modes(HYPR_MONITOR["availableModes"])
        self.assertEqual(modes[0], {
            "width": 3840, "height": 2160,
            "rates": [143.99, 120.0, 119.88, 60.0, 59.94, 30.0, 29.97],
        })
        self.assertEqual(modes[2]["rates"], [143.98, 120.0, 119.88, 60.0, 59.94])

    def test_resolutions_largest_first_and_unique(self):
        modes = monitors.unique_modes(HYPR_MONITOR["availableModes"])
        self.assertEqual(
            [(m["width"], m["height"]) for m in modes],
            [(3840, 2160), (2560, 1440), (1920, 1080), (1280, 1024), (640, 480)],
        )

    def test_ignores_garbage(self):
        self.assertEqual(monitors.unique_modes(["nonsense", "", None, "800x600@60Hz"]),
                         [{"width": 800, "height": 600, "rates": [60.0]}])


class NormalizeTest(unittest.TestCase):
    def test_fields_and_capabilities(self):
        out = monitors.normalize([HYPR_MONITOR], {})[0]
        self.assertEqual(out["name"], "DP-4")
        self.assertEqual(out["dimensions"], "3840x2160")
        self.assertEqual(out["framerate"], "120")
        self.assertEqual(out["refresh"], 120.0)
        self.assertTrue(out["active"])
        self.assertEqual(out["diagonal"], 43.0)
        self.assertEqual(out["caps"], {"hdr": True, "wide": True, "vrr": True})
        self.assertEqual(out["bitdepth"], 8)
        self.assertEqual(out["vrr"], 0)
        self.assertEqual(out["mirrorOf"], "")
        self.assertEqual(out["spec"], {
            "name": "DP-4",
            "mode": "3840x2160@120.00",
            "position": "0x0",
            "scale": 1,
            "transform": 0,
            "vrr": 0,
            "cm": "srgb",
            "bitdepth": 8,
            "sdrbrightness": 1,
            "sdrsaturation": 1,
            "mirror": "",
        })

    def test_saved_vrr_mode_wins_over_live_flag(self):
        # vrr=2 (fullscreen only) reads as inactive on the desktop.
        out = monitors.normalize([HYPR_MONITOR], {"DP-4": {"vrr": 2}})[0]
        self.assertEqual(out["vrr"], 2)
        self.assertEqual(out["spec"]["vrr"], 2)

    def test_live_vrr_without_saved_mode(self):
        mon = dict(HYPR_MONITOR, vrr=True)
        self.assertEqual(monitors.normalize([mon], {})[0]["vrr"], 1)

    def test_ten_bit_and_fractional_refresh(self):
        mon = dict(HYPR_MONITOR, currentFormat="XRGB2101010", refreshRate=119.88)
        out = monitors.normalize([mon], {})[0]
        self.assertEqual(out["bitdepth"], 10)
        self.assertEqual(out["framerate"], "119.88")
        self.assertEqual(out["spec"]["mode"], "3840x2160@119.88")

    def test_disabled_monitor(self):
        mon = dict(HYPR_MONITOR, disabled=True)
        self.assertFalse(monitors.normalize([mon], {})[0]["active"])

    def test_missing_hardware_details(self):
        mon = {k: v for k, v in HYPR_MONITOR.items() if k != "hardwareDetails"}
        self.assertEqual(monitors.normalize([mon], {})[0]["caps"],
                         {"hdr": False, "wide": False, "vrr": False})


class LuaTest(unittest.TestCase):
    def test_full_spec(self):
        lua = monitors.lua_monitor({
            "name": "DP-4", "mode": "2560x1440@143.97", "position": "0x0",
            "scale": 1.25, "transform": 1, "vrr": 2, "cm": "hdr", "bitdepth": 10,
            "sdrbrightness": 1.2, "sdrsaturation": 0.95, "mirror": "",
        })
        self.assertEqual(
            lua,
            'hl.monitor({ output = "DP-4", mode = "2560x1440@143.97", position = "0x0", '
            'scale = 1.25, transform = 1, vrr = 2, cm = "hdr", bitdepth = 10, '
            'sdrbrightness = 1.2, sdrsaturation = 0.95 })',
        )

    def test_mirror_and_minimal_spec(self):
        lua = monitors.lua_monitor({"name": "HDMI-A-1", "mode": "preferred",
                                    "position": "auto", "scale": 1, "mirror": "DP-4"})
        self.assertEqual(lua, 'hl.monitor({ output = "HDMI-A-1", mode = "preferred", '
                              'position = "auto", scale = 1, mirror = "DP-4" })')

    def test_names_cannot_break_out_of_the_lua_string(self):
        for name in ['DP-4", disabled = true, x = "', "DP 4", "DP-4\n"]:
            with self.assertRaises(ValueError):
                monitors.lua_monitor({"name": name, "mode": "preferred", "position": "auto", "scale": 1})
        with self.assertRaises(ValueError):
            monitors.lua_monitor({"name": "DP-4", "mode": "preferred", "position": "auto",
                                  "scale": 1, "mirror": "DP-4"})

    def test_rejects_bad_values(self):
        with self.assertRaises(ValueError):
            monitors.lua_monitor({"name": "DP-4", "mode": "x", "position": "0x0", "scale": 1, "cm": "nope"})
        with self.assertRaises(ValueError):
            monitors.lua_monitor({"name": "DP-4", "mode": "preferred", "position": "0x0", "scale": 9})
        with self.assertRaises(ValueError):
            monitors.lua_monitor({"name": "", "mode": "preferred", "position": "0x0", "scale": 1})
        with self.assertRaises(ValueError):
            monitors.lua_monitor({"name": "DP-4", "mode": "1x1@60\n", "position": "0x0", "scale": 1})


DEFAULT_CONFIG = textwrap.dedent("""\
    hl.monitor({
      output = "",
      mode = "preferred",
      position = "auto",
      scale = 1.0,
    })
""")


class ConfigBlockTest(unittest.TestCase):
    SPEC = {"name": "DP-4", "mode": "3840x2160@143.99", "position": "0x0", "scale": 1,
            "transform": 0, "vrr": 1, "cm": "srgb", "bitdepth": 8,
            "sdrbrightness": 1, "sdrsaturation": 1, "mirror": ""}

    def test_appends_block_and_keeps_user_lines(self):
        text = monitors.update_config_text(DEFAULT_CONFIG, {"DP-4": self.SPEC})
        self.assertTrue(text.startswith(DEFAULT_CONFIG))
        self.assertIn(monitors.lua_monitor(self.SPEC), text)
        self.assertEqual(monitors.read_saved(text), {"DP-4": self.SPEC})

    def test_replaces_existing_block(self):
        first = monitors.update_config_text(DEFAULT_CONFIG, {"DP-4": self.SPEC})
        changed = dict(self.SPEC, vrr=2)
        second = monitors.update_config_text(first, {"DP-4": changed})
        self.assertEqual(second.count(monitors.BLOCK_START), 1)
        self.assertEqual(monitors.read_saved(second), {"DP-4": changed})
        self.assertTrue(second.startswith(DEFAULT_CONFIG))

    def test_read_saved_without_block(self):
        self.assertEqual(monitors.read_saved(DEFAULT_CONFIG), {})
        self.assertEqual(monitors.read_saved("-- flux:display {broken"), {})


class CliTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.config = self.dir / "monitors.lua"
        self.config.write_text(DEFAULT_CONFIG)
        self.log = self.dir / "hyprctl.log"
        fake = self.dir / "hyprctl"
        fake.write_text(textwrap.dedent(f"""\
            #!/bin/sh
            printf '%s\\n' "$*" >> {self.log}
            case "$1" in
              monitors) cat {self.dir / 'monitors.json'} ;;
              eval) case "$2" in *bogus*) echo "error: unknown field" ;; *) echo ok ;; esac ;;
            esac
        """))
        fake.chmod(fake.stat().st_mode | stat.S_IEXEC)
        (self.dir / "monitors.json").write_text(json.dumps([HYPR_MONITOR]))

    def tearDown(self):
        self.tmp.cleanup()

    def run_cli(self, *args):
        env = dict(os.environ, FLUX_HYPRCTL=str(self.dir / "hyprctl"),
                   FLUX_MONITORS_CONFIG=str(self.config))
        return subprocess.run([sys.executable, "-I", str(SCRIPT), *args],
                              capture_output=True, text=True, env=env)

    def test_query(self):
        res = self.run_cli("query")
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        self.assertEqual(data[0]["name"], "DP-4")
        self.assertEqual(len(data[0]["modes"]), 5)

    def test_apply_runs_eval(self):
        spec = dict(ConfigBlockTest.SPEC)
        res = self.run_cli("apply", json.dumps(spec))
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("eval " + monitors.lua_monitor(spec), self.log.read_text())

    def test_apply_reports_hyprland_error(self):
        spec = dict(ConfigBlockTest.SPEC, name="bogus")
        res = self.run_cli("apply", json.dumps(spec))
        self.assertEqual(res.returncode, 1)
        self.assertIn("unknown field", res.stderr)

    def test_apply_rejects_invalid_spec_without_calling_hyprctl(self):
        res = self.run_cli("apply", json.dumps(dict(ConfigBlockTest.SPEC, cm="nope")))
        self.assertEqual(res.returncode, 2)
        self.assertFalse(self.log.exists())

    def test_save_then_query_reads_saved_vrr(self):
        spec = dict(ConfigBlockTest.SPEC, vrr=3)
        res = self.run_cli("save", json.dumps(spec))
        self.assertEqual(res.returncode, 0, res.stderr)
        text = self.config.read_text()
        self.assertTrue(text.startswith(DEFAULT_CONFIG))
        self.assertIn("vrr = 3", text)
        data = json.loads(self.run_cli("query").stdout)
        self.assertEqual(data[0]["vrr"], 3)

    def test_save_follows_symlink(self):
        real = self.dir / "dotfiles.lua"
        real.write_text(DEFAULT_CONFIG)
        self.config.unlink()
        self.config.symlink_to(real)
        res = self.run_cli("save", json.dumps(ConfigBlockTest.SPEC))
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertTrue(self.config.is_symlink())
        self.assertIn(monitors.BLOCK_START, real.read_text())


if __name__ == "__main__":
    unittest.main()
