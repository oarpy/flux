#!/usr/bin/env python3
"""Keybindings for Settings > Keybindings and the keybindings overlay.

  keybinds.py list [--compositor C]          print every bind as JSON: the ones in the
                                             compositor's own keybinds file, the user's
                                             own binds, and the catalog of flux actions
  keybinds.py add --key K (--action ID | --command CMD) [--label L] [--replace]
                                             add a bind of the user's own; --replace
                                             lets it take a key flux already binds
  keybinds.py remove ID                      remove one of the user's own binds
  keybinds.py apply [--compositor C|all]     write the generated include file again
  keybinds.py command ID                     print the command of one of the user's binds

The user's binds live in ~/.config/flux/keybinds.json, the one source of truth.
For each installed compositor flux writes them to a file of its own next to the
shipped keybinds file (user-keybinds.lua, .kdl, .conf, .toml) and makes sure the
compositor's main config includes it. The installer replaces the shipped config
files on a reinstall, so the include file is generated again from the JSON
whenever the binds change and on `apply`.

A command that only uses plain characters goes into the include file as it is.
Anything else (quotes, `;`, `$`, commas...) would need escaping in five
different syntaxes, so the include file runs `fluxsh keybinds run <id>` and
fluxsh reads the command back from the JSON.

Keys are written the same way everywhere: modifiers in the order
Super, Ctrl, Alt, Shift, then an xkb key name, joined with "+": "Super+Shift+K".
"""
import json
import os
import re
import secrets
import shutil
import subprocess
import sys
import tempfile

try:
    import tomllib
except ImportError:  # Python < 3.11
    tomllib = None

COMPOSITORS = ("hyprland", "niri", "sway", "mango", "umbriel")
CONFIG_DIRS = {"hyprland": "hypr", "niri": "niri", "sway": "sway", "mango": "mango", "umbriel": "umbriel"}
MOD_ORDER = ("Super", "Ctrl", "Alt", "Shift")
MOD_ALIASES = {
    "super": "Super", "mod": "Super", "mod4": "Super", "win": "Super", "logo": "Super", "meta": "Super",
    "$mod": "Super", "mainmod": "Super",
    "ctrl": "Ctrl", "control": "Ctrl",
    "alt": "Alt", "mod1": "Alt",
    "shift": "Shift",
    "none": None,
}
# How keys are shown; anything not here keeps its own name (single letters upper-cased).
KEY_DISPLAY = {
    "return": "Enter", "enter": "Enter", "space": "Space", "backspace": "Backspace", "tab": "Tab",
    "escape": "Esc", "delete": "Delete", "insert": "Insert", "home": "Home", "end": "End",
    "prior": "Page Up", "page_up": "Page Up", "next": "Page Down", "page_down": "Page Down",
    "left": "←", "right": "→", "up": "↑", "down": "↓", "print": "Print",
    "slash": "/", "backslash": "\\", "comma": ",", "period": ".", "semicolon": ";", "apostrophe": "'",
    "minus": "-", "equal": "=", "grave": "`", "bracketleft": "[", "bracketright": "]",
    "mouse:272": "Left click", "mouse:273": "Right click", "mouse:274": "Middle click",
    "mouse_down": "Scroll down", "mouse_up": "Scroll up",
    "wheelscrolldown": "Scroll down", "wheelscrollup": "Scroll up",
    "xf86audioraisevolume": "Volume up", "xf86audiolowervolume": "Volume down",
    "xf86audiomute": "Mute", "xf86audiomicmute": "Mic mute", "xf86audioplay": "Play",
    "xf86audiopause": "Pause", "xf86audionext": "Next track", "xf86audioprev": "Previous track",
    "xf86monbrightnessup": "Brightness up", "xf86monbrightnessdown": "Brightness down",
    "xf86poweroff": "Power",
}
KEY_NAME_RE = re.compile(r"^(?:[A-Za-z0-9]|F[1-9]|F1[0-9]|F2[0-4]|[A-Za-z][A-Za-z0-9_]{1,31})$")
ID_RE = re.compile(r"^[a-z0-9]{4,16}$")
# A command made of these characters means the same thing to every compositor
# and to `sh -c`, so it can be written into the include file without escaping.
PLAIN_COMMAND_RE = re.compile(r"^[A-Za-z0-9 _./:=+@%-]+$")
MAX_COMMAND = 500
MAX_LABEL = 80

# The flux actions a user can bind without knowing the command. QML shows
# guide.keybinds.catalog.<id> and falls back to the label.
CATALOG = [
    {"id": "launcher", "label": "Open the app launcher", "command": "fluxsh msg toggle launcher", "category": "shell"},
    {"id": "launcher_packages", "label": "Search packages", "command": "fluxsh msg toggle launcher packages", "category": "shell"},
    {"id": "clipboard", "label": "Open the clipboard history", "command": "fluxsh msg toggle clipboard", "category": "shell"},
    {"id": "settings", "label": "Open settings", "command": "fluxsh msg toggle settings", "category": "shell"},
    {"id": "keybinds", "label": "Show keybindings", "command": "fluxsh msg toggle keybinds", "category": "shell"},
    {"id": "system", "label": "Open the system panel", "command": "fluxsh msg toggle system", "category": "shell"},
    {"id": "calendar", "label": "Open the calendar", "command": "fluxsh msg toggle calendar", "category": "shell"},
    {"id": "music", "label": "Open the media player", "command": "fluxsh msg toggle music", "category": "shell"},
    {"id": "network", "label": "Open network settings", "command": "fluxsh msg toggle network", "category": "shell"},
    {"id": "volume", "label": "Open the volume panel", "command": "fluxsh msg toggle volume", "category": "shell"},
    {"id": "wallpaper", "label": "Open the wallpaper picker", "command": "fluxsh msg toggle wallpaper", "category": "shell"},
    {"id": "notifications", "label": "Open notifications", "command": "fluxsh msg toggle notifications", "category": "shell"},
    {"id": "todo", "label": "Open tasks", "command": "fluxsh msg toggle todo", "category": "shell"},
    {"id": "bar_autohide", "label": "Toggle bar autohide", "command": "fluxsh msg bar autohide", "category": "shell"},
    {"id": "browser", "label": "Open the web browser", "command": "fluxsh browser", "category": "apps"},
    {"id": "reload", "label": "Reload the shell", "command": "fluxsh reload", "category": "system"},
    {"id": "lock", "label": "Lock the screen", "command": "fluxsh lock", "category": "system"},
    {"id": "screenshot", "label": "Take a screenshot of an area", "command": "fluxsh screenshot", "category": "system"},
    {"id": "screenshot_edit", "label": "Screenshot an area and edit it", "command": "fluxsh screenshot --edit", "category": "system"},
    {"id": "screenshot_full", "label": "Take a screenshot of the screen", "command": "fluxsh screenshot --full", "category": "system"},
    {"id": "screenshot_full_edit", "label": "Screenshot the screen and edit it", "command": "fluxsh screenshot --full --edit", "category": "system"},
    {"id": "colorpicker", "label": "Pick a color", "command": "fluxsh colorpicker", "category": "system"},
    {"id": "volume_raise", "label": "Raise the volume", "command": "fluxsh volume raise", "category": "media"},
    {"id": "volume_lower", "label": "Lower the volume", "command": "fluxsh volume lower", "category": "media"},
    {"id": "volume_mute", "label": "Mute the sound", "command": "fluxsh volume mute-toggle", "category": "media"},
    {"id": "mic_mute", "label": "Mute the microphone", "command": "fluxsh volume mic-toggle", "category": "media"},
    {"id": "brightness_raise", "label": "Raise the brightness", "command": "fluxsh brightness raise", "category": "media"},
    {"id": "brightness_lower", "label": "Lower the brightness", "command": "fluxsh brightness lower", "category": "media"},
    {"id": "play_pause", "label": "Play or pause media", "command": "playerctl play-pause", "category": "media"},
    {"id": "media_next", "label": "Next track", "command": "playerctl next", "category": "media"},
    {"id": "media_prev", "label": "Previous track", "command": "playerctl previous", "category": "media"},
]
CATALOG_BY_ID = {c["id"]: c for c in CATALOG}
CATALOG_BY_COMMAND = {c["command"]: c for c in CATALOG}

WINDOW_WORDS = ("window", "column", "focus", "move", "resize", "close", "kill", "float", "fullscreen",
                "maximize", "exchange", "setmfact", "scratchpad", "overview", "layout", "split", "drag")
WORKSPACE_WORDS = ("workspace", "tag", "view")


class KeybindError(Exception):
    pass


# --------------------------------------------------------------------------- paths

def config_home():
    return os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")


def user_file():
    return os.environ.get("FLUX_KEYBINDS_FILE") or os.path.join(config_home(), "flux", "keybinds.json")


def compositor_dir(comp):
    return os.path.join(config_home(), CONFIG_DIRS[comp])


def detect_compositor():
    env = os.environ
    desktop = (env.get("XDG_CURRENT_DESKTOP") or env.get("DESKTOP_SESSION") or "").lower()
    if env.get("NIRI_SOCKET") or "niri" in desktop:
        return "niri"
    if env.get("MANGO_INSTANCE_SIGNATURE") or "mango" in desktop:
        return "mango"
    if env.get("UMBRIEL_SOCKET") or "umbriel" in desktop:
        return "umbriel"
    if env.get("SWAYSOCK") or "sway" in desktop:
        return "sway"
    if env.get("HYPRLAND_INSTANCE_SIGNATURE") or "hyprland" in desktop:
        return "hyprland"
    return "unknown"


def _sway_include_dir(base):
    """Sway's modular files live in configDir/ (older layouts used config/)."""
    for name in ("configDir", "config"):
        if os.path.isdir(os.path.join(base, name)):
            return name
    return "configDir"


def layout(comp):
    """Where the main config, the shipped keybinds file and the generated file live."""
    base = compositor_dir(comp)
    if comp == "hyprland":
        return {
            "main": os.path.join(base, "hyprland.lua"),
            "keybinds": [os.path.join(base, "config", "keybinds.lua")],
            "variables": [os.path.join(base, "config", "variables.lua")],
            "generated": os.path.join(base, "config", "user-keybinds.lua"),
            "include": 'require("config/user-keybinds")',
        }
    if comp == "niri":
        return {
            "main": os.path.join(base, "config.kdl"),
            "keybinds": [os.path.join(base, "config", "keybinds.kdl")],
            "variables": [],
            "generated": os.path.join(base, "config", "user-keybinds.kdl"),
            "include": 'include "config/user-keybinds.kdl"',
        }
    if comp == "sway":
        sub = _sway_include_dir(base)
        return {
            "main": os.path.join(base, "config"),
            "keybinds": [os.path.join(base, sub, "keybinds")],
            "variables": [os.path.join(base, sub, "variables")],
            "generated": os.path.join(base, sub, "user-keybinds"),
            "include": "include %s/user-keybinds" % sub,
        }
    if comp == "mango":
        return {
            "main": os.path.join(base, "config.conf"),
            "keybinds": [os.path.join(base, "config", "keybinds.conf")],
            "variables": [],
            "generated": os.path.join(base, "config", "user-keybinds.conf"),
            "include": "source=./config/user-keybinds.conf",
        }
    if comp == "umbriel":
        return {
            "main": os.path.join(base, "config.toml"),
            "keybinds": [os.path.join(base, "config", "keybinds.toml")],
            "variables": [],
            "generated": os.path.join(base, "config", "user-keybinds.toml"),
            "include": '"config/user-keybinds.toml"',
        }
    raise KeybindError("unknown compositor: %s" % comp)


def _read(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except (OSError, UnicodeDecodeError):
        return ""


def _write_atomic(path, text):
    directory = os.path.dirname(path) or "."
    os.makedirs(directory, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".flux-keybinds-", dir=directory)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        if os.path.exists(path):
            shutil.copymode(path, tmp)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


# --------------------------------------------------------------------------- keys

def normalize_combo(mods, key):
    """Canonical "Super+Shift+K" from a list of modifier names and a key name."""
    seen = set()
    for m in mods:
        name = MOD_ALIASES.get(m.strip().lower(), "?")
        if name == "?":
            return None
        if name:
            seen.add(name)
    key = canonical_key(key)
    if not key:
        return None
    return "+".join([m for m in MOD_ORDER if m in seen] + [key])


# Compositors spell key names in any case (RETURN, Return, Slash, slash):
# write the common ones the way xkb names them, so the same key reads the same.
CANONICAL_KEYS = {k.lower(): k for k in (
    "Return", "space", "BackSpace", "Tab", "Escape", "Delete", "Insert", "Home", "End", "Prior", "Next",
    "Left", "Right", "Up", "Down", "Print", "slash", "backslash", "comma", "period", "semicolon",
    "apostrophe", "minus", "equal", "grave", "bracketleft", "bracketright",
)}
CANONICAL_KEYS.update({"enter": "Return", "page_up": "Prior", "page_down": "Next", "esc": "Escape"})


def canonical_key(key):
    key = key.strip()
    if len(key) == 1 and key.isalpha():
        return key.upper()
    low = key.lower()
    if low in CANONICAL_KEYS:
        return CANONICAL_KEYS[low]
    if re.fullmatch(r"f\d{1,2}", low):
        return low.upper()
    return key


def split_combo(text, sep="+"):
    """Split "SUPER + SHIFT + K" or "Mod+Shift+K" into (mods, key)."""
    parts = [p.strip() for p in text.split(sep)]
    parts = [p for p in parts if p != ""]
    if not parts:
        return [], ""
    return parts[:-1], parts[-1]


def combo_key(combo):
    """What two binds must share to clash: modifiers and key, case ignored."""
    return combo.lower()


def display_parts(combo):
    mods, key = split_combo(combo)
    shown = KEY_DISPLAY.get(key.lower())
    if shown is None:
        shown = key.upper() if len(key) == 1 else key
    return mods + [shown]


def validate_key(combo):
    combo = combo.strip()
    if combo.endswith("+") or "++" in combo:
        raise KeybindError("not a key: %s" % combo)
    mods, key = split_combo(combo)
    if key.lower() in MOD_ALIASES:
        raise KeybindError("a shortcut needs a key besides the modifiers: %s" % combo)
    for m in mods:
        if m not in MOD_ORDER:
            raise KeybindError("unknown modifier: %s" % m)
    if len(set(mods)) != len(mods):
        raise KeybindError("repeated modifier in %s" % combo)
    if not KEY_NAME_RE.match(key):
        raise KeybindError("not a key name: %s" % key)
    canonical = normalize_combo(mods, key)
    if canonical is None:
        raise KeybindError("not a key: %s" % combo)
    return canonical


# --------------------------------------------------------------------------- describing actions

def _humanize(action):
    words = [w for w in action.split() if not w.startswith("--")]
    text = re.sub(r"[_.]+", " ", " ".join(words))
    text = re.sub(r"(?<=[A-Za-z])-+(?=[A-Za-z])", " ", text).strip()
    text = re.sub(r"\s+", " ", text)
    return text[:1].upper() + text[1:] if text else action


def describe(action, command):
    """(category, catalog id, English label) for a bind."""
    if command:
        entry = CATALOG_BY_COMMAND.get(command.strip())
        if entry:
            return entry["category"], entry["id"], entry["label"]
        words = command.split()
        if words[:3] == ["fluxsh", "msg", "workspace"] and len(words) >= 4:
            if len(words) >= 5 and words[4] == "move":
                return "workspaces", "", "Move window to workspace %s" % words[3]
            return "workspaces", "", "Go to workspace %s" % words[3]
        if words[:3] in (["fluxsh", "msg", "toggle"], ["fluxsh", "msg", "open"]) and len(words) >= 4:
            return "shell", "", "Open %s" % words[3]
        if words and words[0] in ("fluxsh", "playerctl", "wpctl", "brightnessctl"):
            category = "media" if words[0] != "fluxsh" else "system"
            return category, "", command
        return "apps", "", "Run %s" % command
    low = action.lower()
    number = re.search(r"(\d+)\s*$", low)
    if "workspace" in low and number:
        if "move" in low:
            return "workspaces", "", "Move window to workspace %s" % number.group(1)
        return "workspaces", "", "Go to workspace %s" % number.group(1)
    if any(w in low for w in WORKSPACE_WORDS):
        return "workspaces", "", _humanize(action)
    if any(w in low for w in WINDOW_WORDS):
        return "windows", "", _humanize(action)
    return "other", "", _humanize(action)


def make_bind(combo, action, command, source, **extra):
    category, catalog, label = describe(action, command)
    if extra.get("title"):
        label = extra.pop("title")
    bind = {
        "key": combo,
        "keys": display_parts(combo),
        "action": action,
        "command": command or "",
        "category": category,
        "catalog": catalog,
        "label": label,
        "source": source,
    }
    bind.update(extra)
    return bind


def _merge_duplicates(binds):
    """Some configs give one key two actions (Mango's bindc pairs): show it once."""
    out = []
    index = {}
    for b in binds:
        k = combo_key(b["key"])
        if k in index:
            prev = out[index[k]]
            prev["action"] = prev["action"] + " + " + b["action"]
            if b["command"] and not prev["command"]:
                prev["command"] = b["command"]
            continue
        index[k] = len(out)
        out.append(b)
    return out


# --------------------------------------------------------------------------- parsers

LUA_STRING_RE = re.compile(r'"((?:[^"\\]|\\.)*)"|\'((?:[^\'\\]|\\.)*)\'')


def _lua_unquote(m):
    s = m.group(1) if m.group(1) is not None else m.group(2)
    return re.sub(r"\\(.)", r"\1", s)


def hypr_variables(texts):
    variables = {"mainMod": "SUPER", "terminal": "kitty"}
    for text in texts:
        for m in re.finditer(r'(?m)^\s*(?:local\s+)?(?:_G\.)?(\w+)\s*=\s*(?:_G\.\w+\s+or\s+)?"([^"]*)"', text):
            variables[m.group(1)] = m.group(2)
    return variables


def _lua_concat(expr, variables):
    """Evaluate `mainMod .. " + F"` style expressions made of strings and names."""
    out = []
    for piece in expr.split(".."):
        piece = piece.strip()
        m = LUA_STRING_RE.fullmatch(piece)
        if m:
            out.append(_lua_unquote(m))
        elif re.fullmatch(r"(?:_G\.)?\w+", piece):
            out.append(variables.get(piece.replace("_G.", ""), piece))
        else:
            return None
    return "".join(out)


def _split_args(text):
    """Split a call's arguments at top-level commas."""
    args, depth, cur, quote = [], 0, [], None
    i = 0
    while i < len(text):
        c = text[i]
        if quote:
            cur.append(c)
            if c == "\\" and i + 1 < len(text):
                cur.append(text[i + 1])
                i += 1
            elif c == quote:
                quote = None
        elif c in "\"'":
            quote = c
            cur.append(c)
        elif c in "([{":
            depth += 1
            cur.append(c)
        elif c in ")]}":
            depth -= 1
            cur.append(c)
        elif c == "," and depth == 0:
            args.append("".join(cur).strip())
            cur = []
        else:
            cur.append(c)
        i += 1
    if "".join(cur).strip():
        args.append("".join(cur).strip())
    return args


LUA_FOR_RE = re.compile(r"(?ms)^[ \t]*for\s+(\w+)\s*=\s*(\d+)\s*,\s*(\d+)\s+do\s*\n(.*?)^[ \t]*end\b")
LUA_LOCAL_RE = re.compile(r"^\s*local\s+(\w+)\s*=\s*tostring\(\s*(\w+)\s*(?:%\s*(\d+))?\s*\)\s*$")


def _expand_lua_loops(text):
    """Unroll `for i = 1, 10 do ... end` loops of hl.bind calls, as the shipped file uses."""
    def unroll(m):
        var, start, stop, body = m.group(1), int(m.group(2)), int(m.group(3)), m.group(4)
        if stop - start > 100:
            return ""
        out = []
        for n in range(start, stop + 1):
            names = {var: str(n)}
            for line in body.splitlines():
                lm = LUA_LOCAL_RE.match(line)
                if lm and lm.group(2) in names:
                    value = int(names[lm.group(2)])
                    if lm.group(3):
                        value %= int(lm.group(3))
                    names[lm.group(1)] = str(value)
                    continue
                if "hl.bind(" not in line:
                    continue
                for name, value in names.items():
                    line = re.sub(r"(?<![\w.\"])%s(?![\w\"])" % re.escape(name), '"%s"' % value, line)
                out.append(line)
        return "\n".join(out) + "\n"
    return LUA_FOR_RE.sub(unroll, text)


def parse_hyprland(text, variables):
    binds = []
    for line in _expand_lua_loops(text).splitlines():
        line = line.strip()
        if not line.startswith("hl.bind(") or not line.endswith(")"):
            continue
        args = _split_args(line[len("hl.bind("):-1])
        if len(args) < 2:
            continue
        combo_text = _lua_concat(args[0], variables)
        if combo_text is None:
            continue
        mods, key = split_combo(combo_text)
        combo = normalize_combo(mods, key)
        if combo is None:
            continue
        dispatcher = args[1]
        command = ""
        m = re.fullmatch(r"hl\.dsp\.exec_cmd\((.*)\)", dispatcher)
        if m:
            command = _lua_concat(m.group(1), variables) or m.group(1)
            action = "exec"
        else:
            m = re.fullmatch(r"hl\.dsp\.([\w.]+)\((.*)\)", dispatcher)
            if not m:
                continue
            action = m.group(1)
            detail = re.findall(r'(\w+)\s*=\s*"([^"]*)"', m.group(2))
            sides = {"l": "left", "r": "right", "u": "up", "d": "down"}
            words = [sides.get(v, v) for k, v in detail if k in ("direction", "action", "mode")]
            steps = re.findall(r'\b([xy])\s*=\s*(-?\d+(?:\.\d+)?)', m.group(2))
            words += ["%s %s" % (k, v) for k, v in steps if float(v) != 0]
            if words:
                action += " " + " ".join(words)
        binds.append(make_bind(combo, action, command, "system"))
    return _merge_duplicates(binds)


KDL_BIND_RE = re.compile(
    r'(?m)^[ \t]*([^\s{}/"][^\s{}]*)((?:[ \t]+[\w-]+=(?:"(?:[^"\\]|\\.)*"|\S+))*)[ \t]*\{([^{}]*)\}')
KDL_STRING_RE = re.compile(r'"((?:[^"\\]|\\.)*)"')


def _kdl_binds_body(text):
    """The text inside every top-level `binds { ... }` block."""
    bodies = []
    for m in re.finditer(r"(?m)^\s*binds\s*\{", text):
        depth, i = 1, m.end()
        while i < len(text) and depth:
            if text[i] == "{":
                depth += 1
            elif text[i] == "}":
                depth -= 1
            i += 1
        bodies.append(text[m.end():i - 1])
    return bodies


def parse_niri(text):
    binds = []
    stripped = re.sub(r"(?m)//.*$", "", text)
    for body in _kdl_binds_body(stripped):
        for m in KDL_BIND_RE.finditer(body):
            mods, key = split_combo(m.group(1))
            combo = normalize_combo(mods, key)
            if combo is None:
                continue
            props = dict(re.findall(r'([\w-]+)=("(?:[^"\\]|\\.)*"|\S+)', m.group(2) or ""))
            statement = m.group(3).strip().rstrip(";").strip()
            if not statement:
                continue
            name = statement.split(None, 1)[0]
            strings = [re.sub(r"\\(.)", r"\1", s) for s in KDL_STRING_RE.findall(statement)]
            command = ""
            if name == "spawn":
                if strings[:2] == ["sh", "-c"] and len(strings) == 3:
                    command = strings[2]
                else:
                    command = " ".join(strings)
            elif name == "spawn-sh":
                command = strings[0] if strings else ""
            action = name if command else " ".join([name] + strings)
            title = props.get("hotkey-overlay-title", "")
            title = title[1:-1] if title.startswith('"') else ""
            binds.append(make_bind(combo, action, command, "system", title=title))
    return _merge_duplicates(binds)


def sway_variables(texts):
    variables = {}
    for text in texts:
        for m in re.finditer(r"(?m)^\s*set\s+(\$\w+)\s+(.+?)\s*$", text):
            variables[m.group(1)] = m.group(2)
    return variables


def parse_sway(text, variables):
    binds = []
    for line in text.splitlines():
        line = line.strip()
        if not line.startswith("bindsym "):
            continue
        tokens = line.split()[1:]
        while tokens and tokens[0].startswith("--"):
            tokens.pop(0)
        if len(tokens) < 2:
            continue
        combo_text = tokens[0]
        for name, value in sorted(variables.items(), key=lambda kv: -len(kv[0])):
            combo_text = combo_text.replace(name, value)
        mods, key = split_combo(combo_text)
        combo = normalize_combo(mods, key)
        if combo is None:
            continue
        rest = " ".join(tokens[1:])
        for name, value in sorted(variables.items(), key=lambda kv: -len(kv[0])):
            rest = rest.replace(name, value)
        command = ""
        if tokens[1] in ("exec", "exec_always"):
            command = rest.split(None, 1)[1] if len(rest.split(None, 1)) > 1 else ""
            if command.startswith("--no-startup-id "):
                command = command[len("--no-startup-id "):]
            action = "exec"
        else:
            action = rest
        binds.append(make_bind(combo, action, command, "system"))
    return _merge_duplicates(binds)


def parse_mango(text):
    binds = []
    for line in text.splitlines():
        m = re.match(r"^\s*(bind[a-z]*|mousebind|axisbind)\s*=\s*([^,]*),([^,]*),([^,]*)(?:,(.*))?$", line)
        if not m:
            continue
        mods = [p for p in m.group(2).split("+") if p.strip()]
        combo = normalize_combo(mods, m.group(3))
        if combo is None:
            continue
        action = m.group(4).strip()
        arg = (m.group(5) or "").strip()
        command = arg if action in ("spawn", "spawn_shell") else ""
        binds.append(make_bind(combo, action if command else (action + (" " + arg if arg else "")), command, "system"))
    return _merge_duplicates(binds)


def parse_umbriel(text):
    if tomllib is None:
        return []
    try:
        data = tomllib.loads(text)
    except Exception:
        return []
    binds = []
    for combo_text, value in (data.get("keybinds") or {}).items():
        action = value.get("action", "") if isinstance(value, dict) else str(value)
        mods, key = split_combo(combo_text)
        combo = normalize_combo(mods, key)
        if combo is None or not action:
            continue
        command = action[len("spawn "):].strip() if action.startswith("spawn ") else ""
        binds.append(make_bind(combo, "spawn" if command else action, command, "system"))
    return _merge_duplicates(binds)


def system_binds(comp):
    paths = layout(comp)
    texts = [_read(p) for p in paths["keybinds"]]
    variables = [_read(p) for p in paths["variables"]]
    out = []
    for text in texts:
        if comp == "hyprland":
            out += parse_hyprland(text, hypr_variables(variables + [text]))
        elif comp == "niri":
            out += parse_niri(text)
        elif comp == "sway":
            out += parse_sway(text, sway_variables(variables + [text]))
        elif comp == "mango":
            out += parse_mango(text)
        elif comp == "umbriel":
            out += parse_umbriel(text)
    return _merge_duplicates(out)


# --------------------------------------------------------------------------- user binds

def load_user():
    raw = _read(user_file())
    if not raw.strip():
        return []
    try:
        data = json.loads(raw)
    except ValueError:
        raise KeybindError("%s is not valid JSON" % user_file())
    binds = data.get("binds", []) if isinstance(data, dict) else []
    out = []
    for b in binds:
        if not isinstance(b, dict):
            continue
        try:
            key = validate_key(str(b.get("key", "")))
        except KeybindError:
            continue
        command = str(b.get("command", "")).strip()
        bid = str(b.get("id", ""))
        if not command or not ID_RE.match(bid):
            continue
        entry = {"id": bid, "key": key, "command": command,
                 "action": str(b.get("action", "") or ""), "label": str(b.get("label", "") or "")}
        if b.get("replace") is True:
            entry["replace"] = True
        out.append(entry)
    return out


def save_user(binds):
    _write_atomic(user_file(), json.dumps({"version": 1, "binds": binds}, indent=2) + "\n")


def user_bind_view(b):
    extra = {"id": b["id"]}
    view = make_bind(b["key"], "exec", b["command"], "user", **extra)
    if b.get("action") in CATALOG_BY_ID:
        entry = CATALOG_BY_ID[b["action"]]
        view["catalog"], view["label"], view["category"] = entry["id"], entry["label"], entry["category"]
    else:
        view["catalog"] = ""
    if b.get("label"):
        view["label"] = b["label"]
        view["catalog"] = ""
    view["custom"] = True
    return view


def bound_command(b):
    """What the generated file runs for a user bind."""
    if PLAIN_COMMAND_RE.match(b["command"]):
        return b["command"]
    return "fluxsh keybinds run %s" % b["id"]


# --------------------------------------------------------------------------- writing

HEADER = "Generated by flux from ~/.config/flux/keybinds.json. Edit your binds in Settings > Keybindings."

# A bind of the user's own may take a key flux already binds ("replace").
# Hyprland runs every bind on a key and sway warns about a second one, so
# their generated file drops flux's bind first. niri lets the bind in the later
# file win. mango and umbriel have no way to drop one, so there flux's bind
# stays and the user's is left out of the file.
CAN_REPLACE = ("hyprland", "sway", "niri")


def replaces(comp, b, system_keys):
    """True if this user bind takes the key of one of flux's binds in this compositor."""
    return bool(b.get("replace")) and combo_key(b["key"]) in system_keys


def render(comp, binds, system_keys=()):
    lines = []
    if comp not in CAN_REPLACE:
        binds = [b for b in binds if not replaces(comp, b, system_keys)]
    if comp == "hyprland":
        lines.append("-- " + HEADER)
        for b in binds:
            mods, key = split_combo(b["key"])
            combo = " + ".join([m.upper() for m in mods] + [key])
            lines.append("-- %s" % b["command"].replace("\n", " "))
            if replaces(comp, b, system_keys):
                lines.append('hl.unbind("%s")' % combo)
            lines.append('hl.bind("%s", hl.dsp.exec_cmd("%s"))' % (combo, bound_command(b)))
    elif comp == "niri":
        lines.append("// " + HEADER)
        lines.append("binds {")
        for b in binds:
            args = " ".join('"%s"' % w for w in ["sh", "-c", bound_command(b)])
            lines.append("    // %s" % b["command"].replace("\n", " "))
            lines.append("    %s { spawn %s; }" % (b["key"], args))
        lines.append("}")
    elif comp == "sway":
        lines.append("# " + HEADER)
        for b in binds:
            mods, key = split_combo(b["key"])
            sway_mods = [{"Super": "Mod4", "Alt": "Mod1"}.get(m, m) for m in mods]
            combo = "+".join(sway_mods + [key])
            lines.append("# %s" % b["command"].replace("\n", " "))
            if replaces(comp, b, system_keys):
                lines.append("unbindsym %s" % combo)
            lines.append("bindsym %s exec %s" % (combo, bound_command(b)))
    elif comp == "mango":
        lines.append("# " + HEADER)
        for b in binds:
            mods, key = split_combo(b["key"])
            lines.append("# %s" % b["command"].replace("\n", " "))
            lines.append("bind=%s,%s,spawn,%s" % ("+".join(m.upper() for m in mods) or "NONE", key, bound_command(b)))
    elif comp == "umbriel":
        lines.append("# " + HEADER)
        lines.append("[keybinds]")
        for b in binds:
            mods, key = split_combo(b["key"])
            combo = "+".join([{"Super": "Mod"}.get(m, m) for m in mods] + [key])
            lines.append("# %s" % b["command"].replace("\n", " "))
            lines.append('"%s" = { action = "spawn %s", repeat = false }' % (combo, bound_command(b)))
    return "\n".join(lines) + "\n"


def ensure_include(comp):
    """Add the generated file to the compositor's main config once. True if it is there."""
    paths = layout(comp)
    main = paths["main"]
    text = _read(main)
    if not text:
        return False
    if paths["include"] in text:
        return True
    if comp == "umbriel":
        # The include list is TOML: put the file after the shipped keybinds entry.
        m = re.search(r'(?m)^(\s*)"config/keybinds\.toml"\s*,?[ \t]*$', text)
        if not m:
            return False
        line = m.group(0)
        fixed = line if line.rstrip().endswith(",") else line.rstrip() + ","
        new = text.replace(line, fixed + "\n" + m.group(1) + paths["include"] + ",", 1)
    else:
        new = text.rstrip("\n") + "\n" + paths["include"] + "\n"
    if os.path.islink(main) or not os.access(main, os.W_OK):
        return False
    _write_atomic(main, new)
    return True


def _validate_config(comp):
    """Ask the compositor to check its config when it can. None means no check ran."""
    main = layout(comp)["main"]
    commands = {
        "niri": ["niri", "validate", "-c", main],
        "mango": ["mango", "-c", main, "-p"],
        "umbriel": ["umbriel", "config", "validate", "-c", main],
    }
    cmd = commands.get(comp)
    if not cmd or not shutil.which(cmd[0]) or os.environ.get("FLUX_KEYBINDS_NO_VALIDATE"):
        return None
    try:
        return subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return None


def reload_compositor(comp):
    if os.environ.get("FLUX_KEYBINDS_NO_RELOAD"):
        return
    commands = {
        "hyprland": ["hyprctl", "reload"],
        "sway": ["swaymsg", "reload"],
        "mango": ["mmsg", "dispatch", "reload_config"],
        # niri and umbriel watch their config files and reload on their own.
    }
    cmd = commands.get(comp)
    if not cmd or not shutil.which(cmd[0]):
        return
    try:
        subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        pass


def installed(comp):
    return os.path.exists(layout(comp)["main"])


def apply(comps, binds=None, reload_current=True):
    """Write the generated file for each compositor. Returns {compositor: status}."""
    if binds is None:
        binds = load_user()
    current = detect_compositor()
    result = {}
    for comp in comps:
        if not installed(comp):
            result[comp] = "absent"
            continue
        path = layout(comp)["generated"]
        before = _read(path) if os.path.exists(path) else None
        system_keys = {combo_key(b["key"]) for b in system_binds(comp)}
        _write_atomic(path, render(comp, binds, system_keys))
        if not ensure_include(comp):
            result[comp] = "no-include"
            continue
        if _validate_config(comp) is False:
            if before is None:
                os.unlink(path)
            else:
                _write_atomic(path, before)
            result[comp] = "invalid"
            continue
        result[comp] = "ok"
        if reload_current and comp == current:
            reload_compositor(comp)
    return result


# --------------------------------------------------------------------------- commands

def cmd_list(comp):
    if comp not in COMPOSITORS:
        system = []
    else:
        system = system_binds(comp)
    user = load_user()
    used = {}
    for b in system:
        used.setdefault(combo_key(b["key"]), b)
    views = []
    replaced = set()
    for b in user:
        v = user_bind_view(b)
        k = combo_key(b["key"])
        clash = used.get(k)
        if clash and b.get("replace") and comp in CAN_REPLACE:
            v["replaces"] = clash["label"]
            replaced.add(k)
        elif clash:
            v["conflict"] = clash["label"]
        views.append(v)
    system = [b for b in system if combo_key(b["key"]) not in replaced]
    return {
        "compositor": comp,
        "userFile": user_file(),
        "generatedFile": layout(comp)["generated"] if comp in COMPOSITORS else "",
        "binds": system + views,
        "catalog": CATALOG,
    }


def cmd_add(comp, key, action, command, label, replace=False):
    key = validate_key(key)
    if action:
        entry = CATALOG_BY_ID.get(action)
        if not entry:
            raise KeybindError("unknown action: %s" % action)
        command = entry["command"]
    command = (command or "").strip()
    if not command:
        raise KeybindError("a bind needs an action or a command")
    if "\n" in command or "\r" in command or "\x00" in command:
        raise KeybindError("the command must be one line")
    if len(command) > MAX_COMMAND:
        raise KeybindError("the command is longer than %d characters" % MAX_COMMAND)
    label = (label or "").strip()[:MAX_LABEL]
    user = load_user()
    k = combo_key(key)
    mine = {combo_key(b["key"]) for b in user}
    if k in mine:
        raise KeybindError("%s is already bound: your bind" % key)
    flux = {}
    if comp in COMPOSITORS:
        for b in system_binds(comp):
            flux.setdefault(combo_key(b["key"]), b["label"])
    if k in flux and not replace:
        raise KeybindError("%s is already bound: %s (add --replace to use it instead)" % (key, flux[k]))
    # Marked even when only another installed compositor binds the key, so the
    # bind does not run twice there.
    takes_flux_key = replace and any(
        k in {combo_key(b["key"]) for b in system_binds(c)} for c in COMPOSITORS if installed(c))
    existing = {b["id"] for b in user}
    bid = secrets.token_hex(4)
    while bid in existing:
        bid = secrets.token_hex(4)
    entry = {"id": bid, "key": key, "command": command, "action": action or "", "label": label}
    if takes_flux_key:
        entry["replace"] = True
    user.append(entry)
    save_user(user)
    return {"added": user_bind_view(entry), "applied": apply(COMPOSITORS, user)}


def cmd_remove(bid):
    user = load_user()
    kept = [b for b in user if b["id"] != bid]
    if len(kept) == len(user):
        raise KeybindError("no bind with id %s" % bid)
    save_user(kept)
    return {"removed": bid, "applied": apply(COMPOSITORS, kept)}


def _opt(args, name, default=""):
    if name in args:
        i = args.index(name)
        if i + 1 >= len(args):
            raise KeybindError("%s needs a value" % name)
        value = args[i + 1]
        del args[i:i + 2]
        return value
    return default


def main(argv):
    args = list(argv[1:])
    if not args:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    verb = args.pop(0)
    try:
        comp = _opt(args, "--compositor") or detect_compositor()
        if verb == "list":
            out = cmd_list(comp)
        elif verb == "add":
            replace = "--replace" in args
            if replace:
                args.remove("--replace")
            out = cmd_add(comp, _opt(args, "--key"), _opt(args, "--action"),
                          _opt(args, "--command"), _opt(args, "--label"), replace)
        elif verb == "remove":
            if not args:
                raise KeybindError("remove needs an id")
            out = cmd_remove(args[0])
        elif verb == "apply":
            comps = COMPOSITORS if comp == "all" else [comp]
            out = {"applied": apply([c for c in comps if c in COMPOSITORS])}
        elif verb == "command":
            if not args:
                raise KeybindError("command needs an id")
            for b in load_user():
                if b["id"] == args[0]:
                    print(b["command"])
                    return 0
            raise KeybindError("no bind with id %s" % args[0])
        else:
            raise KeybindError("unknown command: %s" % verb)
    except KeybindError as e:
        print(str(e), file=sys.stderr)
        return 1
    print(json.dumps(out))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
