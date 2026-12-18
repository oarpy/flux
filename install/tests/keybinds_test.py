#!/usr/bin/env python3
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import tomllib
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / "src" / "scripts" / "keybinds" / "keybinds.py"
COMPOSITORS = REPO / "compositors"

spec = importlib.util.spec_from_file_location("keybinds", SCRIPT)
kb = importlib.util.module_from_spec(spec)
spec.loader.exec_module(kb)

# Shipped compositor folder -> the folder name under ~/.config.
DEPLOYED = {"hyprland": "hypr", "niri": "niri", "sway": "sway", "mango": "mango", "umbriel": "umbriel"}


class Env(unittest.TestCase):
    """A fake ~/.config with every shipped compositor config deployed."""

    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="flux-keybinds-test-")
        self.addCleanup(shutil.rmtree, self.tmp)
        for comp, name in DEPLOYED.items():
            shutil.copytree(COMPOSITORS / comp, os.path.join(self.tmp, name))
        self.env = {
            "XDG_CONFIG_HOME": self.tmp,
            "FLUX_KEYBINDS_NO_RELOAD": "1",
            "FLUX_KEYBINDS_NO_VALIDATE": "1",
            "PATH": os.environ.get("PATH", ""),
        }
        self._saved = {k: os.environ.get(k) for k in list(self.env) + ["FLUX_KEYBINDS_FILE"] + kb_env_keys()}
        for k in kb_env_keys() + ["FLUX_KEYBINDS_FILE"]:
            os.environ.pop(k, None)
        os.environ.update(self.env)
        self.addCleanup(self._restore)

    def _restore(self):
        for k, v in self._saved.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v

    def run_cli(self, *args, comp="hyprland"):
        env = dict(self.env)
        proc = subprocess.run([sys.executable, "-I", str(SCRIPT)] + list(args) + ["--compositor", comp],
                              env=env, capture_output=True, text=True)
        return proc

    def path(self, *parts):
        return os.path.join(self.tmp, *parts)

    def read(self, *parts):
        with open(self.path(*parts), encoding="utf-8") as f:
            return f.read()


def kb_env_keys():
    return ["NIRI_SOCKET", "MANGO_INSTANCE_SIGNATURE", "UMBRIEL_SOCKET", "SWAYSOCK",
            "HYPRLAND_INSTANCE_SIGNATURE", "XDG_CURRENT_DESKTOP", "DESKTOP_SESSION"]


class ParseShippedTest(Env):
    def binds(self, comp):
        return {b["key"]: b for b in kb.system_binds(comp)}

    def test_every_compositor_lists_the_shell_binds(self):
        for comp in DEPLOYED:
            with self.subTest(comp=comp):
                binds = self.binds(comp)
                self.assertGreater(len(binds), 40)
                self.assertEqual(binds["Super+space"]["catalog"], "launcher")
                self.assertEqual(binds["Super+Shift+P"]["catalog"], "launcher_packages")
                self.assertEqual(binds["Super+Shift+N"]["catalog"], "todo")
                self.assertEqual(binds["Super+Shift+B"]["catalog"], "browser")
                self.assertEqual(binds["Super+Shift+S"]["catalog"], "screenshot")
                self.assertEqual(binds["Super+Escape"]["catalog"], "system")
                self.assertEqual(binds["Super+H"]["catalog"], "settings")
                self.assertNotIn("Super+D", binds)
                self.assertNotIn("Super+B", binds)
                self.assertEqual(binds["Super+slash"]["catalog"], "keybinds")
                self.assertEqual(binds["Super+slash"]["keys"], ["Super", "/"])
                self.assertEqual(binds["Super+L"]["catalog"], "lock")
                self.assertEqual(binds["Super+1"]["category"], "workspaces")
                self.assertEqual(binds["Super+Shift+1"]["label"], "Move window to workspace 1")
                if comp not in ("mango", "umbriel"):  # nine workspaces there
                    self.assertEqual(binds["Super+0"]["label"], "Go to workspace 10")
                self.assertEqual(binds["Super+Q"]["category"], "windows")
                self.assertEqual(binds["Super+F"]["command"], "firefox")
                self.assertEqual(binds["Print"]["catalog"], "screenshot")

    def test_hyprland_unrolls_the_workspace_loop_and_reads_variables(self):
        binds = self.binds("hyprland")
        for n in range(1, 10):
            self.assertIn("Super+%d" % n, binds)
            self.assertEqual(binds["Super+%d" % n]["command"], "fluxsh msg workspace %d" % n)
        self.assertEqual(binds["Super+Return"]["command"], "kitty")
        self.assertEqual(binds["Super+Return"]["keys"], ["Super", "Enter"])
        self.assertNotIn("Super+key", binds)

    def test_one_key_with_two_actions_is_listed_once(self):
        binds = kb.system_binds("mango")
        keys = [b["key"] for b in binds]
        self.assertEqual(len(keys), len(set(k.lower() for k in keys)))
        self.assertIn("+", {b["key"]: b for b in binds}["Super+Ctrl+Up"]["action"])

    def test_sway_resolves_mod_variable(self):
        binds = self.binds("sway")
        self.assertIn("Super+Shift+F", binds)
        self.assertEqual(binds["Super+Return"]["command"], "kitty")

    def test_niri_hotkey_title_wins(self):
        text = 'binds {\n    Mod+T hotkey-overlay-title="Open a terminal" { spawn "kitty"; }\n    Mod+Z { spawn-sh "a | b"; }\n}\n'
        binds = {b["key"]: b for b in kb.parse_niri(text)}
        self.assertEqual(binds["Super+T"]["label"], "Open a terminal")
        self.assertEqual(binds["Super+Z"]["command"], "a | b")

    def test_missing_config_lists_nothing(self):
        shutil.rmtree(self.path("niri"))
        self.assertEqual(kb.system_binds("niri"), [])


class AddRemoveTest(Env):
    def test_add_catalog_action_writes_every_compositor(self):
        proc = self.run_cli("add", "--key", "Super+Shift+K", "--action", "todo")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        out = json.loads(proc.stdout)
        self.assertEqual(out["added"]["catalog"], "todo")
        self.assertEqual(set(out["applied"].values()), {"ok"})

        self.assertIn('hl.bind("SUPER + SHIFT + K", hl.dsp.exec_cmd("fluxsh msg toggle todo"))',
                      self.read("hypr", "config", "user-keybinds.lua"))
        self.assertIn('Super+Shift+K { spawn "sh" "-c" "fluxsh msg toggle todo"; }',
                      self.read("niri", "config", "user-keybinds.kdl"))
        self.assertIn("bindsym Mod4+Shift+K exec fluxsh msg toggle todo",
                      self.read("sway", "configDir", "user-keybinds"))
        self.assertIn("bind=SUPER+SHIFT,K,spawn,fluxsh msg toggle todo",
                      self.read("mango", "config", "user-keybinds.conf"))
        umbriel = tomllib.loads(self.read("umbriel", "config", "user-keybinds.toml"))
        self.assertEqual(umbriel["keybinds"]["Mod+Shift+K"]["action"], "spawn fluxsh msg toggle todo")

    def test_generated_files_read_back_as_the_same_binds(self):
        self.assertEqual(self.run_cli("add", "--key", "Super+Alt+T", "--command", "kitty -e btop").returncode, 0)
        texts = {
            "hyprland": kb.parse_hyprland(self.read("hypr", "config", "user-keybinds.lua"), {}),
            "niri": kb.parse_niri(self.read("niri", "config", "user-keybinds.kdl")),
            "sway": kb.parse_sway(self.read("sway", "configDir", "user-keybinds"), {}),
            "mango": kb.parse_mango(self.read("mango", "config", "user-keybinds.conf")),
            "umbriel": kb.parse_umbriel(self.read("umbriel", "config", "user-keybinds.toml")),
        }
        for comp, binds in texts.items():
            with self.subTest(comp=comp):
                self.assertEqual([(b["key"], b["command"]) for b in binds], [("Super+Alt+T", "kitty -e btop")])

    def test_command_with_shell_syntax_runs_through_fluxsh(self):
        proc = self.run_cli("add", "--key", "Super+Alt+N", "--command", "notify-send \"hi; there\" $USER, ok")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        bid = json.loads(proc.stdout)["added"]["id"]
        lua = self.read("hypr", "config", "user-keybinds.lua")
        self.assertIn('hl.dsp.exec_cmd("fluxsh keybinds run %s")' % bid, lua)
        self.assertNotIn('exec_cmd("notify-send', lua)
        mango = self.read("mango", "config", "user-keybinds.conf")
        self.assertIn("bind=SUPER+ALT,N,spawn,fluxsh keybinds run %s" % bid, mango)
        out = subprocess.run([sys.executable, "-I", str(SCRIPT), "command", bid], env=self.env,
                             capture_output=True, text=True)
        self.assertEqual(out.stdout.strip(), "notify-send \"hi; there\" $USER, ok")

    def test_include_is_added_once(self):
        main = self.path("hypr", "hyprland.lua")
        with open(main) as f:
            text = f.read().replace('require("config/user-keybinds")\n', "")
        with open(main, "w") as f:
            f.write(text)
        self.assertEqual(self.run_cli("add", "--key", "Super+Alt+A", "--command", "kitty").returncode, 0)
        self.assertEqual(self.run_cli("add", "--key", "Super+Alt+B", "--command", "kitty").returncode, 0)
        self.assertEqual(self.read("hypr", "hyprland.lua").count('require("config/user-keybinds")'), 1)

    def test_umbriel_include_list_stays_valid_toml(self):
        main = self.path("umbriel", "config.toml")
        with open(main) as f:
            text = f.read().replace('  "config/user-keybinds.toml",\n', "")
        with open(main, "w") as f:
            f.write(text)
        self.assertTrue(kb.ensure_include("umbriel"))
        files = tomllib.loads(self.read("umbriel", "config.toml"))["include"]["files"]
        at = files.index("config/keybinds.toml")
        self.assertEqual(files[at + 1], "config/user-keybinds.toml")
        self.assertEqual(files[-1], "config/user.toml")

    def test_taken_key_is_refused(self):
        proc = self.run_cli("add", "--key", "Super+space", "--command", "kitty")
        self.assertEqual(proc.returncode, 1)
        self.assertIn("already bound", proc.stderr)
        self.assertEqual(self.run_cli("add", "--key", "Super+Alt+K", "--command", "a").returncode, 0)
        proc = self.run_cli("add", "--key", "super+alt+k", "--command", "b")
        self.assertEqual(proc.returncode, 1)

    def test_replace_takes_a_flux_key(self):
        proc = self.run_cli("add", "--key", "Super+space", "--action", "todo", "--replace")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        out = json.loads(proc.stdout)
        self.assertEqual(set(out["applied"].values()), {"ok"})
        saved = json.loads(self.read("flux", "keybinds.json"))["binds"]
        self.assertTrue(saved[0]["replace"])

        lua = self.read("hypr", "config", "user-keybinds.lua")
        unbind = lua.index('hl.unbind("SUPER + space")')
        self.assertLess(unbind, lua.index('hl.bind("SUPER + space", hl.dsp.exec_cmd("fluxsh msg toggle todo"))'))
        sway = self.read("sway", "configDir", "user-keybinds")
        self.assertLess(sway.index("unbindsym Mod4+space"),
                        sway.index("bindsym Mod4+space exec fluxsh msg toggle todo"))
        # niri lets a bind in a later file win; mango and umbriel cannot drop
        # flux's bind, so theirs stays and the user's is left out.
        self.assertIn('Super+space { spawn "sh" "-c" "fluxsh msg toggle todo"; }',
                      self.read("niri", "config", "user-keybinds.kdl"))
        self.assertNotIn("bind=SUPER,space", self.read("mango", "config", "user-keybinds.conf"))
        umbriel = tomllib.loads(self.read("umbriel", "config", "user-keybinds.toml"))
        self.assertNotIn("Mod+space", umbriel.get("keybinds", {}))

    def test_replaced_flux_bind_leaves_the_list(self):
        self.run_cli("add", "--key", "Super+space", "--action", "todo", "--replace")
        binds = json.loads(self.run_cli("list").stdout)["binds"]
        on_key = [b for b in binds if b["key"] == "Super+space"]
        self.assertEqual([b["source"] for b in on_key], ["user"])
        self.assertEqual(on_key[0]["replaces"], "Open the app launcher")
        self.assertNotIn("conflict", on_key[0])

        binds = json.loads(self.run_cli("list", comp="mango").stdout)["binds"]
        on_key = [b for b in binds if b["key"] == "Super+space"]
        self.assertEqual(sorted(b["source"] for b in on_key), ["system", "user"])
        mine = [b for b in on_key if b["source"] == "user"][0]
        self.assertEqual(mine["conflict"], "Open the app launcher")
        self.assertNotIn("replaces", mine)

    def test_removing_the_replacement_brings_flux_back(self):
        bid = json.loads(self.run_cli("add", "--key", "Super+space", "--action", "todo",
                                      "--replace").stdout)["added"]["id"]
        self.assertEqual(self.run_cli("remove", bid).returncode, 0)
        self.assertNotIn("unbind", self.read("hypr", "config", "user-keybinds.lua"))
        self.assertNotIn("unbindsym", self.read("sway", "configDir", "user-keybinds"))

    def test_replace_never_takes_a_key_of_your_own(self):
        self.assertEqual(self.run_cli("add", "--key", "Super+Alt+K", "--command", "a").returncode, 0)
        proc = self.run_cli("add", "--key", "Super+Alt+K", "--command", "b", "--replace")
        self.assertEqual(proc.returncode, 1)
        self.assertIn("already bound", proc.stderr)

    def test_replace_on_a_free_key_is_a_plain_bind(self):
        proc = self.run_cli("add", "--key", "Super+Alt+J", "--command", "kitty", "--replace")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertNotIn("replace", json.loads(self.read("flux", "keybinds.json"))["binds"][0])
        self.assertNotIn("unbind", self.read("hypr", "config", "user-keybinds.lua"))

    def test_bad_input_is_refused(self):
        cases = [
            ("--key", "Hyper+K", "--command", "kitty"),
            ("--key", "Super+Super+K", "--command", "kitty"),
            ("--key", "Super+", "--command", "kitty"),
            ("--key", "Super+K\"", "--command", "kitty"),
            ("--key", "Super+Alt+K", "--command", "   "),
            ("--key", "Super+Alt+K", "--command", "a\nb"),
            ("--key", "Super+Alt+K", "--action", "nope"),
        ]
        for args in cases:
            with self.subTest(args=args):
                self.assertEqual(self.run_cli("add", *args).returncode, 1)
        self.assertFalse(os.path.exists(self.path("flux", "keybinds.json")))

    def test_remove_drops_the_bind_everywhere(self):
        bid = json.loads(self.run_cli("add", "--key", "Super+Alt+R", "--command", "kitty").stdout)["added"]["id"]
        self.assertIn("SUPER + ALT + R", self.read("hypr", "config", "user-keybinds.lua"))
        self.assertEqual(self.run_cli("remove", bid).returncode, 0)
        self.assertNotIn("SUPER + ALT + R", self.read("hypr", "config", "user-keybinds.lua"))
        self.assertNotIn("Super+Alt+R", self.read("niri", "config", "user-keybinds.kdl"))
        self.assertEqual(self.run_cli("remove", bid).returncode, 1)

    def test_list_marks_user_binds(self):
        self.run_cli("add", "--key", "Super+Alt+L", "--command", "kitty", "--label", "Terminal")
        out = json.loads(self.run_cli("list").stdout)
        mine = [b for b in out["binds"] if b["source"] == "user"]
        self.assertEqual(len(mine), 1)
        self.assertEqual(mine[0]["label"], "Terminal")
        self.assertEqual(mine[0]["keys"], ["Super", "Alt", "L"])
        self.assertEqual(len(out["catalog"]), len(kb.CATALOG))

    def test_bind_already_in_the_compositor_is_flagged(self):
        with open(self.path("flux", "keybinds.json") if os.path.isdir(self.path("flux")) else self._mk(), "w") as f:
            json.dump({"version": 1, "binds": [{"id": "abcd1234", "key": "Super+space", "command": "kitty"}]}, f)
        out = json.loads(self.run_cli("list").stdout)
        mine = [b for b in out["binds"] if b["source"] == "user"]
        self.assertEqual(mine[0]["conflict"], "Open the app launcher")

    def _mk(self):
        os.makedirs(self.path("flux"), exist_ok=True)
        return self.path("flux", "keybinds.json")

    def test_apply_rewrites_a_reset_file(self):
        self.run_cli("add", "--key", "Super+Alt+P", "--command", "kitty")
        shutil.copy(COMPOSITORS / "hyprland" / "config" / "user-keybinds.lua",
                    self.path("hypr", "config", "user-keybinds.lua"))
        self.assertNotIn("SUPER + ALT + P", self.read("hypr", "config", "user-keybinds.lua"))
        self.assertEqual(self.run_cli("apply", comp="all").returncode, 0)
        self.assertIn("SUPER + ALT + P", self.read("hypr", "config", "user-keybinds.lua"))

    def test_absent_compositor_is_skipped(self):
        shutil.rmtree(self.path("mango"))
        out = json.loads(self.run_cli("add", "--key", "Super+Alt+M", "--command", "kitty").stdout)
        self.assertEqual(out["applied"]["mango"], "absent")
        self.assertFalse(os.path.exists(self.path("mango")))


class ShippedPlaceholderTest(unittest.TestCase):
    def test_placeholders_match_an_empty_render(self):
        shipped = {
            "hyprland": COMPOSITORS / "hyprland" / "config" / "user-keybinds.lua",
            "niri": COMPOSITORS / "niri" / "config" / "user-keybinds.kdl",
            "sway": COMPOSITORS / "sway" / "configDir" / "user-keybinds",
            "mango": COMPOSITORS / "mango" / "config" / "user-keybinds.conf",
            "umbriel": COMPOSITORS / "umbriel" / "config" / "user-keybinds.toml",
        }
        for comp, path in shipped.items():
            with self.subTest(comp=comp):
                self.assertEqual(path.read_text(), kb.render(comp, []))

    def test_main_configs_include_the_generated_file(self):
        mains = {
            "hyprland": COMPOSITORS / "hyprland" / "hyprland.lua",
            "niri": COMPOSITORS / "niri" / "config.kdl",
            "sway": COMPOSITORS / "sway" / "config",
            "mango": COMPOSITORS / "mango" / "config.conf",
            "umbriel": COMPOSITORS / "umbriel" / "config.toml",
        }
        includes = {
            "hyprland": 'require("config/user-keybinds")',
            "niri": 'include "config/user-keybinds.kdl"',
            "sway": "include configDir/user-keybinds",
            "mango": "source=./config/user-keybinds.conf",
            "umbriel": '"config/user-keybinds.toml"',
        }
        for comp, path in mains.items():
            with self.subTest(comp=comp):
                self.assertEqual(path.read_text().count(includes[comp]), 1)


if __name__ == "__main__":
    unittest.main()
