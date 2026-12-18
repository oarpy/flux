#!/usr/bin/env python3
"""Hands the Flux wallpaper and palette to the SDDM login screen.

The greeter runs as the sddm user and cannot read the user's home, so the
installer creates a folder the user owns and everyone can read
(/var/lib/flux/sddm). This writes background.jpg and theme.conf.user there;
the theme folder links theme.conf.user, which SDDM reads over theme.conf.

usage: sddm_sync.py IMAGE PALETTE MODE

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


def render_conf(mode, background, roles):
    lines = ["[General]", f'mode="{mode}"', f'background="{background}"']
    for m in MODES:
        for role in ROLE_ORDER:
            lines.append(f'{m}{role}="{roles[m][role]}"')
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


def sync(image, palette, mode, target):
    image, palette, target = Path(image), Path(palette), Path(target)
    if mode not in MODES:
        mode = "dark"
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
        _atomic_write(target / "theme.conf.user", render_conf(mode, str(bg), roles).encode("utf-8"))
    except (OSError, subprocess.SubprocessError):
        return False
    return True


def main(argv):
    if len(argv) != 4:
        sys.stderr.write("usage: sddm_sync.py IMAGE PALETTE MODE\n")
        return 2
    target = os.environ.get("FLUX_SDDM_DIR") or DEFAULT_DIR
    try:
        sync(argv[1], argv[2], argv[3], target)
    except Exception:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
