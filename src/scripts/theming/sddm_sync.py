#!/usr/bin/env python3
"""Hands the Flux wallpaper and palette to the SDDM login screen.

The greeter runs as the sddm user and cannot read the user's home, so the
installer creates a folder the user owns and everyone can read
(/var/lib/flux/sddm). This writes background.jpg and theme.conf.user there;
the theme folder links theme.conf.user, which SDDM reads over theme.conf.

The interface style (theme.style, "classic" or "bento") goes along as style=;
it is the optional STYLE argument or, without it, read from Flux's settings.json.

usage: sddm_sync.py IMAGE PALETTE MODE [STYLE]

Never fails its caller: with no folder, a folder it cannot write, or bad
input it writes nothing and exits 0.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

DEFAULT_DIR = "/var/lib/flux/sddm"
MODES = ("dark", "light")
HEX_RE = re.compile(r"^#[0-9a-fA-F]{6}$")
GLASS_ALPHA = {"dark": "E6", "light": "EB"}
SOFT_BLEND = 0.15
MAX_SIZE = "3840x2160>"

ROLE_SOURCES = {
    "Text": "on_surface",
    "Accent": "primary",
    "Surface": "surface_container",
    "SurfaceHigh": "surface_container_high",
    "SurfaceHighest": "surface_container_highest",
    "OnAccent": "on_primary",
    "Error": "error",
}
ROLE_ORDER = ("Text", "Accent", "AccentSoft", "Surface", "SurfaceGlass", "SurfaceHigh",
              "SurfaceHighest", "OnAccent", "Error")
STYLES = ("classic", "bento")

# The Bento roles, as ThemeBackend derives them. Optional: a palette without these
# colours still syncs, and the greeter derives them from the roles above.
BENTO_SOURCES = {
    "Lowest": "surface_container_lowest",
    "Container": "surface_container",
    "Primary": "primary",
    "Ink": "on_surface",
    "Base": "surface",
    "Subtext": "on_surface_variant",
    "AccentBlock": "primary_container",
    "Block2": "secondary_container",
}
BENTO_ORDER = ("Ground", "Tile", "Active", "OnActive", "Subtext", "AccentBlock", "Block2")


def _colour(colors, name, mode):
    entry = colors.get(name)
    if not isinstance(entry, dict):
        return None
    for key in (mode, "default"):
        val = entry.get(key)
        if isinstance(val, dict):
            hexval = val.get("color") or val.get("hex")
            if isinstance(hexval, str) and HEX_RE.match(hexval):
                return hexval
            return None
    return None


def _blend(a, b, t):
    ca = [int(a[i:i + 2], 16) for i in (1, 3, 5)]
    cb = [int(b[i:i + 2], 16) for i in (1, 3, 5)]
    return "#" + "".join("%02x" % round(x * (1 - t) + y * t) for x, y in zip(ca, cb))


def palette_roles(palette, mode):
    colors = palette.get("colors") if isinstance(palette, dict) else None
    if not isinstance(colors, dict):
        return None
    roles = {}
    for role, name in ROLE_SOURCES.items():
        val = _colour(colors, name, mode)
        if val is None:
            return None
        roles[role] = val
    roles["AccentSoft"] = _blend(roles["Accent"], roles["Surface"], SOFT_BLEND)
    roles["SurfaceGlass"] = "#" + GLASS_ALPHA[mode] + roles["Surface"][1:]
    return roles


def _luminance(hexval):
    r, g, b = (int(hexval[i:i + 2], 16) / 255 for i in (1, 3, 5))
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def bento_roles(palette, mode):
    """The darker of the two surfaces is the ground, the other the tile; the active
    colour is the primary on a dark ground and the ink on a light one."""
    colors = palette.get("colors") if isinstance(palette, dict) else None
    if not isinstance(colors, dict):
        return None
    src = {}
    for key, name in BENTO_SOURCES.items():
        val = _colour(colors, name, mode)
        if val is None:
            return None
        src[key] = val
    lowest_darker = _luminance(src["Lowest"]) <= _luminance(src["Container"])
    ground = src["Lowest"] if lowest_darker else src["Container"]
    tile = src["Container"] if lowest_darker else src["Lowest"]
    dark = _luminance(src["Ink"]) > _luminance(ground)
    return {
        "Ground": ground,
        "Tile": tile,
        "Active": src["Primary"] if dark else src["Ink"],
        "OnActive": src["Base"],
        "Subtext": src["Subtext"],
        "AccentBlock": src["AccentBlock"],
        "Block2": src["Block2"],
    }


def read_style(settings_path):
    try:
        data = json.loads(Path(settings_path).read_text(encoding="utf-8"))
        theme = data.get("theme") if isinstance(data, dict) else None
        style = theme.get("style") if isinstance(theme, dict) else None
    except (OSError, ValueError):
        return "classic"
    return style if style in STYLES else "classic"


def default_settings_path():
    env = os.environ.get("QS_SETTINGS", "")
    if env and os.path.isabs(env):
        return env
    config = os.environ.get("XDG_CONFIG_HOME", "") or os.path.join(os.path.expanduser("~"), ".config")
    return os.path.join(config, "flux", "settings.json")


def render_conf(mode, background, roles, style="classic", bento=None):
    lines = ["[General]", f'mode="{mode}"', f'style="{style}"', f'background="{background}"']
    for m in MODES:
        for role in ROLE_ORDER:
            lines.append(f'{m}{role}="{roles[m][role]}"')
    if bento and all(bento.get(m) for m in MODES):
        for m in MODES:
            for role in BENTO_ORDER:
                lines.append(f'{m}Bento{role}="{bento[m][role]}"')
    return "\n".join(lines) + "\n"


def _atomic_write(path, data):
    if path.is_file() and not path.is_symlink():
        try:
            if path.read_bytes() == data:
                return
        except OSError:
            pass
    fd, tmp = tempfile.mkstemp(prefix="." + path.name + ".", dir=str(path.parent))
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
        os.chmod(tmp, 0o644)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def _source_sig(image):
    st = os.stat(image)
    return [os.path.realpath(image), st.st_mtime_ns, st.st_size]


def _write_background(image, target):
    dest = target / "background.jpg"
    fd, tmp = tempfile.mkstemp(prefix=".background.", suffix=".jpg", dir=str(target))
    os.close(fd)
    try:
        encoded = False
        for tool in ("magick", "convert"):
            exe = shutil.which(tool)
            if not exe:
                continue
            proc = subprocess.run(
                [exe, str(image) + "[0]", "-auto-orient", "-resize", MAX_SIZE, "-quality", "90", "jpg:" + tmp],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60,
            )
            if proc.returncode == 0 and os.path.getsize(tmp) > 0:
                encoded = True
                break
        if not encoded:
            # Qt reads the image by its content, so a PNG under a .jpg name still shows.
            shutil.copyfile(image, tmp)
        os.chmod(tmp, 0o644)
        os.replace(tmp, dest)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
    return dest


def sync(image, palette, mode, target, style="classic"):
    image, palette, target = Path(image), Path(palette), Path(target)
    if mode not in MODES:
        mode = "dark"
    if style not in STYLES:
        style = "classic"
    if not target.is_dir() or not os.access(target, os.W_OK | os.X_OK):
        return False
    if not image.is_file():
        return False
    try:
        data = json.loads(palette.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return False
    roles = {m: palette_roles(data, m) for m in MODES}
    if any(r is None for r in roles.values()):
        return False
    bento = {m: bento_roles(data, m) for m in MODES}

    try:
        sig = _source_sig(image)
        sig_path = target / ".source.json"
        bg = target / "background.jpg"
        try:
            old_sig = json.loads(sig_path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            old_sig = None
        if old_sig != sig or not bg.is_file():
            _write_background(image, target)
            _atomic_write(sig_path, (json.dumps(sig) + "\n").encode("utf-8"))
        _atomic_write(target / "theme.conf.user", render_conf(mode, str(bg), roles, style, bento).encode("utf-8"))
    except (OSError, subprocess.SubprocessError):
        return False
    return True


def main(argv):
    if len(argv) not in (4, 5):
        sys.stderr.write("usage: sddm_sync.py IMAGE PALETTE MODE [STYLE]\n")
        return 2
    target = os.environ.get("FLUX_SDDM_DIR") or DEFAULT_DIR
    try:
        style = argv[4] if len(argv) == 5 else read_style(default_settings_path())
        sync(argv[1], argv[2], argv[3], target, style)
    except Exception:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
