#!/usr/bin/env python3
"""Monitor modes and live output settings for Settings > Display (Hyprland).

  monitors.py query          print the monitors as JSON (unique modes, capabilities,
                             and a `spec` that reproduces the current state)
  monitors.py apply <spec>   apply a spec live with `hyprctl eval hl.monitor(...)`
  monitors.py save <spec>    write the spec to the managed block of monitors.lua

A spec is a JSON object: name, mode, position, scale and optionally transform,
vrr, cm, bitdepth, sdrbrightness, sdrsaturation and mirror. Hyprland replaces a
monitor's whole rule on every hl.monitor call, so a spec always carries every
setting, not only the one that changed.

The saved block keeps the specs as JSON on a comment line too, because Hyprland
does not report the VRR setting (only whether VRR is active right now).
"""
import json
import math
import os
import re
import subprocess
import sys
import tempfile

BLOCK_START = "-- >>> flux display"
BLOCK_END = "-- <<< flux display"
SAVED_PREFIX = "-- flux:display "

COLOR_MODES = {"auto", "srgb", "wide", "edid", "hdr", "hdredid", "dcip3", "dp3", "adobe"}
MODE_RE = re.compile(r"^(\d+)x(\d+)@(\d+(?:\.\d+)?)Hz$")
SPEC_MODE_RE = re.compile(r"^(preferred|highres|highrr|\d+x\d+(@\d+(\.\d+)?)?)$")
POSITION_RE = re.compile(r"^(auto|-?\d+x-?\d+)$")
NAME_RE = re.compile(r"^[^\s\"\\\x00-\x1f]{1,64}$")


def hyprctl():
    return os.environ.get("FLUX_HYPRCTL") or "hyprctl"


def config_path():
    override = os.environ.get("FLUX_MONITORS_CONFIG")
    if override:
        return override
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    split = os.path.join(base, "hypr", "config", "monitors.lua")
    if os.path.exists(split):
        return split
    return os.path.join(base, "hypr", "hyprland.lua")


def _num(value):
    """Format a number the way a person would write it in Lua: 1, 1.25, 0.667."""
    value = float(value)
    if value.is_integer():
        return str(int(value))
    return ("%.3f" % value).rstrip("0").rstrip(".")


def unique_modes(available):
    """Group "WxH@RHz" strings by resolution, each rate once, largest first."""
    by_res = {}
    for item in available or []:
        if not isinstance(item, str):
            continue
        m = MODE_RE.fullmatch(item.strip())
        if not m:
            continue
        w, h, rate = int(m.group(1)), int(m.group(2)), round(float(m.group(3)), 2)
        rates = by_res.setdefault((w, h), set())
        rates.add(rate)
    ordered = sorted(by_res.items(), key=lambda kv: (kv[0][0] * kv[0][1], kv[0][0]), reverse=True)
    return [{"width": w, "height": h, "rates": sorted(rates, reverse=True)} for (w, h), rates in ordered]


def _rate_label(rate):
    rate = round(float(rate), 2)
    return _num(rate) if abs(rate - round(rate)) >= 0.005 else str(int(round(rate)))


def normalize(raw, saved):
    out = []
    for mon in raw or []:
        name = mon.get("name") or ""
        if not name:
            continue
        hw = mon.get("hardwareDetails") or {}
        width = int(mon.get("width") or 0)
        height = int(mon.get("height") or 0)
        refresh = round(float(mon.get("refreshRate") or 0), 2)
        pw = int(mon.get("physicalWidth") or 0)
        ph = int(mon.get("physicalHeight") or 0)
        diagonal = round(math.hypot(pw, ph) / 25.4, 1) if pw > 0 and ph > 0 else None
        live_vrr = 1 if mon.get("vrr") else 0
        saved_mon = saved.get(name) or {}
        vrr = saved_mon.get("vrr", live_vrr)
        if not isinstance(vrr, int) or not 0 <= vrr <= 3:
            vrr = live_vrr
        bitdepth = 10 if "2101010" in str(mon.get("currentFormat") or "") else 8
        mirror = mon.get("mirrorOf") or ""
        if mirror == "none":
            mirror = ""
        cm = mon.get("colorManagementPreset") or "auto"
        if cm not in COLOR_MODES:
            cm = "auto"
        scale = mon.get("scale", 1)
        sdr_b = mon.get("sdrBrightness", 1)
        sdr_s = mon.get("sdrSaturation", 1)
        modes = unique_modes(mon.get("availableModes"))
        if width and height and refresh and not any(
                m["width"] == width and m["height"] == height for m in modes):
            modes.insert(0, {"width": width, "height": height, "rates": [refresh]})

        spec = {
            "name": name,
            "mode": "%dx%d@%.2f" % (width, height, refresh) if width and height and refresh else "preferred",
            "position": "%dx%d" % (int(mon.get("x") or 0), int(mon.get("y") or 0)),
            "scale": scale,
            "transform": int(mon.get("transform") or 0),
            "vrr": vrr,
            "cm": cm,
            "bitdepth": bitdepth,
            "sdrbrightness": sdr_b,
            "sdrsaturation": sdr_s,
            "mirror": mirror,
        }
        out.append({
            "name": name,
            "description": mon.get("description") or "",
            "make": mon.get("make") or "",
            "model": mon.get("model") or "",
            "active": not mon.get("disabled", False),
            "width": width,
            "height": height,
            "refresh": refresh,
            "dimensions": "%dx%d" % (width, height),
            "framerate": _rate_label(refresh) if refresh else "60",
            "x": int(mon.get("x") or 0),
            "y": int(mon.get("y") or 0),
            "scale": scale,
            "transform": int(mon.get("transform") or 0),
            "physicalWidth": pw,
            "physicalHeight": ph,
            "diagonal": diagonal,
            "vrr": vrr,
            "vrrActive": bool(mon.get("vrr")),
            "cm": cm,
            "bitdepth": bitdepth,
            "sdrBrightness": sdr_b,
            "sdrSaturation": sdr_s,
            "mirrorOf": mirror,
            "caps": {
                "hdr": bool(hw.get("hdr")),
                "wide": bool(hw.get("bt2020")),
                "vrr": bool(hw.get("vrrCapable")),
            },
            "modes": modes,
            "spec": spec,
        })
    return out


def _quote(value):
    return '"' + str(value).replace("\\", "\\\\").replace('"', '\\"') + '"'


def _number(spec, key, low, high, integer=False):
    value = spec[key]
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValueError("%s must be a number" % key)
    if integer and int(value) != value:
        raise ValueError("%s must be a whole number" % key)
    if not low <= value <= high:
        raise ValueError("%s out of range" % key)
    return _num(value)


def lua_monitor(spec):
    name = str(spec.get("name") or "")
    if not NAME_RE.fullmatch(name):
        raise ValueError("bad output name")
    mode = str(spec.get("mode") or "preferred")
    if not SPEC_MODE_RE.fullmatch(mode):
        raise ValueError("bad mode")
    position = str(spec.get("position") or "auto")
    if not POSITION_RE.fullmatch(position):
        raise ValueError("bad position")

    parts = ["output = " + _quote(name), "mode = " + _quote(mode), "position = " + _quote(position),
             "scale = " + _number(spec, "scale", 0.25, 4)]
    if "transform" in spec:
        parts.append("transform = " + _number(spec, "transform", 0, 7, True))
    if "vrr" in spec:
        parts.append("vrr = " + _number(spec, "vrr", 0, 3, True))
    if "cm" in spec:
        if spec["cm"] not in COLOR_MODES:
            raise ValueError("bad color mode")
        parts.append("cm = " + _quote(spec["cm"]))
    if "bitdepth" in spec:
        if spec["bitdepth"] not in (8, 10):
            raise ValueError("bitdepth must be 8 or 10")
        parts.append("bitdepth = " + _num(spec["bitdepth"]))
    if "sdrbrightness" in spec:
        parts.append("sdrbrightness = " + _number(spec, "sdrbrightness", 0.1, 5))
    if "sdrsaturation" in spec:
        parts.append("sdrsaturation = " + _number(spec, "sdrsaturation", 0, 3))
    mirror = spec.get("mirror") or ""
    if mirror:
        if not NAME_RE.fullmatch(str(mirror)) or mirror == name:
            raise ValueError("bad mirror output")
        parts.append("mirror = " + _quote(mirror))
    return "hl.monitor({ " + ", ".join(parts) + " })"


def read_saved(text):
    for line in text.splitlines():
        if line.startswith(SAVED_PREFIX):
            try:
                data = json.loads(line[len(SAVED_PREFIX):])
            except ValueError:
                return {}
            return data if isinstance(data, dict) else {}
    return {}


def render_block(specs):
    lines = [BLOCK_START + " (written by Settings > Display; edits inside this block are replaced)",
             SAVED_PREFIX + json.dumps(specs, sort_keys=True, separators=(",", ":"))]
    for name in sorted(specs):
        lines.append(lua_monitor(specs[name]))
    lines.append(BLOCK_END)
    return "\n".join(lines) + "\n"


def update_config_text(text, specs):
    block = render_block(specs)
    start = text.find(BLOCK_START)
    if start != -1:
        end = text.find(BLOCK_END, start)
        if end != -1:
            end = text.find("\n", end)
            end = len(text) if end == -1 else end + 1
            return text[:start] + block + text[end:]
    if text and not text.endswith("\n"):
        text += "\n"
    return text + ("\n" if text else "") + block


def _read_text(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except FileNotFoundError:
        return ""


def _write_atomic(path, text):
    path = os.path.realpath(path)
    directory = os.path.dirname(path)
    os.makedirs(directory, exist_ok=True)
    mode = os.stat(path).st_mode & 0o777 if os.path.exists(path) else 0o644
    fd, tmp = tempfile.mkstemp(prefix=".monitors.", dir=directory)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except FileNotFoundError:
            pass
        raise


def cmd_query():
    res = subprocess.run([hyprctl(), "monitors", "all", "-j"], capture_output=True, text=True)
    try:
        raw = json.loads(res.stdout or "[]")
    except ValueError:
        raw = []
    saved = read_saved(_read_text(config_path()))
    print(json.dumps(normalize(raw if isinstance(raw, list) else [], saved)))
    return 0


def _parse_spec(arg):
    spec = json.loads(arg)
    if not isinstance(spec, dict):
        raise ValueError("spec must be an object")
    return spec, lua_monitor(spec)


def cmd_apply(arg):
    try:
        _, lua = _parse_spec(arg)
    except ValueError as e:
        print(str(e), file=sys.stderr)
        return 2
    res = subprocess.run([hyprctl(), "eval", lua], capture_output=True, text=True)
    out = (res.stdout or "").strip()
    if res.returncode != 0 or out.lower().startswith("error") or (out and out != "ok"):
        print(out or res.stderr.strip() or "hyprctl failed", file=sys.stderr)
        return 1
    return 0


def cmd_save(arg):
    try:
        spec, _ = _parse_spec(arg)
    except ValueError as e:
        print(str(e), file=sys.stderr)
        return 2
    path = config_path()
    text = _read_text(path)
    specs = read_saved(text)
    specs[spec["name"]] = spec
    _write_atomic(path, update_config_text(text, specs))
    return 0


def main(argv):
    if len(argv) >= 1 and argv[0] == "query":
        return cmd_query()
    if len(argv) == 2 and argv[0] == "apply":
        return cmd_apply(argv[1])
    if len(argv) == 2 and argv[0] == "save":
        return cmd_save(argv[1])
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
