#!/usr/bin/env python3

import argparse
import collections
import dataclasses
import fcntl
import importlib.util
import json
import math
import os
import pty
import re
import select
import shutil
import signal
import struct
import subprocess
import sys
import termios
import threading
import time
import unicodedata



def _load_logo_pixel_module():
    path = os.path.join(os.path.dirname(os.path.realpath(__file__)), "logo_pixel.py")
    if not os.path.isfile(path):
        return None
    try:
        spec = importlib.util.spec_from_file_location("flux_logo_pixel", path)
        if spec is None or spec.loader is None:
            return None
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        return mod
    except Exception:
        return None


LOGO_PIXEL_MOD = _load_logo_pixel_module()
try:
    LOGO_MARK = LOGO_PIXEL_MOD.LogoMark.load() if LOGO_PIXEL_MOD is not None else None
except Exception:
    LOGO_MARK = None

ANSI_RE = re.compile(r"\x1b(?:\][^\x07\x1b]*(?:\x07|\x1b\\)|\[[0-?]*[ -/]*[@-~]|[@-Z\\-_])")
WP_PROGRESS_RE = re.compile(r"(\d+)%\s*\((\d+)/(\d+)\)")
MISSING_COUNT_RE = re.compile(r"\b(\d+)\s+missing\b", re.IGNORECASE)
INSTALLING_PKG_RE = re.compile(r"(?:^::\s*|Installing\s+)([a-zA-Z0-9_.+-]+)")
PACMAN_TXN_LINE_RE = re.compile(r"^\(\s*\d+/\d+\)\s+(.*)$")
PACMAN_DL_TOTAL_RE = re.compile(r"\(\s*\d+/\d+\)\s+[\d.,]+\s+[KMGT]?i?B\s.*?(\d{1,3})%\s*$")
SUDO_PROMPT_MARKER = "[flux-sudo] "
PROMPT_RE = re.compile(r"(?:\[[yYnN]/[yYnN]\]|\(y/n\)|password[^:]*:\s*|import[^?]*\?\s*|proceed[^?]*\?\s*|:\s*$|\?\s*$)", re.IGNORECASE)

SPINNER_FRAMES = ("⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏")
COMMAND_RE = re.compile(r"(?<![\w/-])fluxd?(?: (?:start|update|--help))?(?![\w-])")
MIN_COLS = 60
MIN_ROWS = 18
EXIT_NO_TERMINAL = 75

# The FLUX wordmark is drawn on a pixel grid ("#" = ink) and converted to
# half-block characters, two pixel rows per terminal row.
WORDMARK_GLYPHS_L = {
    "F": ("#######", "#######", "##.....", "##.....", "######.", "######.", "##.....", "##.....", "##.....", "##....."),
    "L": ("##.....",) * 8 + ("#######", "#######"),
    "U": ("##...##",) * 8 + ("#######", ".#####."),
    "X": ("##....##", "##....##", ".##..##.", "..####..", "...##...", "...##...", "..####..", ".##..##.", "##....##", "##....##"),
}
WORDMARK_GLYPHS_M = {
    "F": ("#####", "##...", "####.", "##...", "##...", "##..."),
    "L": ("##...",) * 5 + ("#####",),
    "U": ("##..##",) * 5 + (".####.",),
    "X": ("##..##", ".####.", "..##..", "..##..", ".####.", "##..##"),
}
WORDMARK_GLYPHS_S = {
    "F": ("###", "#..", "##.", "#.."),
    "L": ("#..", "#..", "#..", "###"),
    "U": ("#.#", "#.#", "#.#", "###"),
    "X": ("#.#", ".#.", ".#.", "#.#"),
}


def bitmap_to_halfblocks(rows):
    out = []
    for i in range(0, len(rows), 2):
        top = rows[i]
        bot = rows[i + 1] if i + 1 < len(rows) else "." * len(top)
        line = []
        for a, b in zip(top, bot):
            on_top = a == "#"
            on_bot = b == "#"
            line.append("█" if on_top and on_bot else ("▀" if on_top else ("▄" if on_bot else " ")))
        out.append("".join(line))
    return tuple(out)


def compose_wordmark(glyphs, word="FLUX", gap=2):
    height = len(glyphs[word[0]])
    rows = [("." * gap).join(glyphs[ch][r] for ch in word) for r in range(height)]
    return bitmap_to_halfblocks(rows)


WORDMARK_L = compose_wordmark(WORDMARK_GLYPHS_L, gap=2)
WORDMARK_M = compose_wordmark(WORDMARK_GLYPHS_M, gap=2)
WORDMARK_S = compose_wordmark(WORDMARK_GLYPHS_S, gap=1)
WORDMARK_XS = ("F L U X",)
WORDMARKS = (WORDMARK_L, WORDMARK_M, WORDMARK_S, WORDMARK_XS)

BRAND_CYAN = (34, 211, 238)
BRAND_VIOLET = (139, 92, 246)

COMPOSITORS = (
    ("hyprland", "Hyprland"),
    ("niri", "Niri"),
    ("sway", "Sway"),
    ("mango", "Mango"),
    ("umbriel", "Umbriel"),
)

DEFAULT_REQUIRED_PKGS = (
    "kitty", "zbar", "tesseract", "tesseract-data-eng",
    "wl-clipboard", "qt6-multimedia",
    "jq", "ddcutil",
    "bluez", "bluez-utils", "networkmanager", "matugen",
    "pipewire", "wireplumber", "pipewire-pulse", "pipewire-alsa", "libpulse", "python",
    "imagemagick", "file",
    "ffmpeg", "fastfetch", "quickshell",
    "grim", "playerctl", "satty", "xdg-desktop-portal-gtk", "power-profiles-daemon", "qt6-wayland",
    "qt6ct", "adwaita-icon-theme", "gpu-screen-recorder", "wf-recorder", "adw-gtk-theme",
    "noto-fonts-emoji",
)


PKG_TAB_OPTIONAL = 3
OPTIONAL_CATALOG_FILE = os.path.join("install", "optional-packages.json")


def load_optional_catalog(project_root):
    """Optional apps offered by the installer, grouped by category.

    A missing or malformed catalog yields no optional packages rather than
    breaking the installer. "check" is the name whose presence means the app
    is already installed: the package's own name, or what it provides (so
    artcraft-pdfcraft-bin counts as installed when any pdfcraft is). An AI agent
    names its Engram integration in "engram"; "npm" marks an app installed with
    npm, and "requires" lists entries picked along with it.
    """
    path = os.path.join(project_root, OPTIONAL_CATALOG_FILE)
    try:
        with open(path, "r", encoding="utf-8") as fh:
            data = json.load(fh)
    except (OSError, ValueError):
        return []
    cats = []
    for cat in data.get("categories", []) if isinstance(data, dict) else []:
        pkgs = [
            {
                "name": str(p["name"]),
                "label": str(p.get("label") or p["name"]),
                "aur": bool(p.get("aur", False)),
                "check": str(p.get("provides") or p["name"]),
                "engram": p["engram"] if isinstance(p.get("engram"), str) else None,
                "npm": p["npm"] if isinstance(p.get("npm"), str) else None,
                "requires": [str(r) for r in p.get("requires", []) if isinstance(r, str)]
                if isinstance(p.get("requires"), list) else [],
            }
            for p in cat.get("packages", [])
            if isinstance(p, dict) and p.get("name")
        ]
        if pkgs and cat.get("id"):
            cats.append({"id": str(cat["id"]), "label": str(cat.get("label") or cat["id"]), "packages": pkgs})
    return cats


def fit_column(needed, minimum, available):
    """Width for a column: what its content needs, within what the row leaves."""
    return max(minimum, min(needed, available))


def strip_ansi(text):
    return ANSI_RE.sub("", text)


def char_width(ch):
    if ch == "\t":
        return 2
    if unicodedata.combining(ch):
        return 0
    cat = unicodedata.category(ch)
    if cat in ("Cc", "Cf"):
        return 0
    ea = unicodedata.east_asian_width(ch)
    if ea in ("W", "F"):
        return 2
    return 1


def display_width(text):
    plain = strip_ansi(text)
    return sum(char_width(ch) for ch in plain)


def truncate_plain(text, max_width):
    if max_width <= 0:
        return ""
    if display_width(text) <= max_width:
        return text
    if max_width == 1:
        return "…"
    out = []
    width = 0
    limit = max_width - 1
    for ch in text:
        cw = char_width(ch)
        if width + cw > limit:
            break
        out.append(ch)
        width += cw
    return "".join(out) + "…"


def truncate_styled(text, max_width):
    if max_width <= 0:
        return ""
    if display_width(text) <= max_width:
        return text
    out = []
    width = 0
    limit = max(0, max_width - 1)
    idx = 0
    length = len(text)
    has_ansi = False
    while idx < length:
        if text[idx] == "\x1b":
            m = ANSI_RE.match(text, idx)
            if m:
                out.append(m.group(0))
                has_ansi = True
                idx = m.end()
                continue
        ch = text[idx]
        cw = char_width(ch)
        if width + cw > limit:
            break
        out.append(ch)
        width += cw
        idx += 1
    if max_width >= 1:
        out.append("…")
    if has_ansi:
        out.append("\x1b[0m")
    return "".join(out)


def pad_right(text, width):
    vis = display_width(text)
    if vis > width:
        text = truncate_styled(text, width)
        vis = display_width(text)
    return text + (" " * max(0, width - vis))


def center_styled(text, width):
    vis = display_width(text)
    if vis >= width:
        return truncate_styled(text, width)
    left = (width - vis) // 2
    right = width - vis - left
    return (" " * left) + text + (" " * right)


def _hard_split(word, width):
    parts = []
    cur = ""
    cur_w = 0
    for ch in word:
        cw = char_width(ch)
        if cur and cur_w + cw > width:
            parts.append(cur)
            cur = ""
            cur_w = 0
        cur += ch
        cur_w += cw
    if cur:
        parts.append(cur)
    return parts or [""]


def wrap_plain(text, width):
    if width <= 4:
        return [truncate_plain(text, max(1, width))]
    lines = []
    for paragraph in text.splitlines():
        words = []
        for word in paragraph.split():
            words.extend(_hard_split(word, width) if display_width(word) > width else [word])
        if not words:
            lines.append("")
            continue
        cur = words[0]
        cur_w = display_width(cur)
        for word in words[1:]:
            ww = display_width(word)
            if cur_w + 1 + ww <= width:
                cur = cur + " " + word
                cur_w += 1 + ww
            else:
                lines.append(cur)
                cur = word
                cur_w = ww
        lines.append(cur)
    return lines or [""]


def format_duration(seconds):
    total = max(0.0, seconds)
    if total < 60:
        return f"{total:4.1f}s"
    mins = int(total // 60)
    secs = int(total % 60)
    return f"{mins:02d}:{secs:02d}"


def format_mmss(seconds):
    total = max(0, int(seconds))
    return f"{total // 60:02d}:{total % 60:02d}"


def rgb_to_256(r, g, b):
    if r == g == b:
        if r < 8:
            return 16
        if r > 248:
            return 231
        return round(((r - 8) / 247) * 24) + 232
    ri = round(r / 255 * 5)
    gi = round(g / 255 * 5)
    bi = round(b / 255 * 5)
    return 16 + 36 * ri + 6 * gi + bi

def lerp_rgb(stops, t):
    t = max(0.0, min(1.0, t))
    if len(stops) == 1:
        return stops[0]
    segs = len(stops) - 1
    pos = t * segs
    seg = min(segs - 1, int(pos))
    frac = pos - seg
    c1, c2 = stops[seg], stops[seg + 1]
    return (
        int(round(c1[0] + (c2[0] - c1[0]) * frac)),
        int(round(c1[1] + (c2[1] - c1[1]) * frac)),
        int(round(c1[2] + (c2[2] - c1[2]) * frac)),
    )


class Theme:
    RESET = "\x1b[0m"
    BOLD = "\x1b[1m"
    DIM = "\x1b[2m"

    def __init__(self, depth=None):
        self.no_color = bool(os.environ.get("NO_COLOR"))
        colorterm = os.environ.get("COLORTERM", "").lower()
        term = os.environ.get("TERM", "").lower()
        term_prog = os.environ.get("TERM_PROGRAM", "").lower()
        if depth is not None:
            self.depth = depth
        elif self.no_color or term == "dumb":
            self.depth = 0
        elif colorterm in ("truecolor", "24bit") or any(
            k in term for k in ("kitty", "foot", "alacritty", "ghostty", "wezterm", "direct")
        ) or term_prog in ("wezterm", "ghostty", "iterm.app", "vscode", "hyper"):
            self.depth = 24
        elif "256color" in term:
            self.depth = 8
        else:
            self.depth = 4

        self.c_accent = BRAND_CYAN
        self.c_violet = BRAND_VIOLET
        self.c_muted = (148, 163, 184)
        self.c_success = (52, 211, 153)
        self.c_warn = (251, 191, 36)
        self.c_danger = (248, 113, 113)
        self.c_rule = (51, 65, 85)
        self.c_dim = (100, 116, 139)
        self.c_dark_fg = (15, 23, 42)
        self.c_text = None
        self.brand = (self.c_accent, self.c_violet)

        self.basic_fg = (
            (self.c_accent, 96),
            ((59, 142, 234), 94),
            (self.c_violet, 95),
            (self.c_success, 92),
            (self.c_warn, 93),
            (self.c_danger, 91),
            (self.c_muted, 37),
            (self.c_dim, 90),
            (self.c_rule, 90),
            (self.c_dark_fg, 30),
        )
        self.basic_bg = {
            self.c_accent: 46,
            self.c_violet: 45,
            self.c_success: 42,
            self.c_warn: 43,
            self.c_danger: 41,
            self.c_muted: 47,
        }

    def _basic_code(self, rgb):
        best = 37
        best_d = None
        for ref, code in self.basic_fg:
            d = (ref[0] - rgb[0]) ** 2 + (ref[1] - rgb[1]) ** 2 + (ref[2] - rgb[2]) ** 2
            if best_d is None or d < best_d:
                best_d = d
                best = code
        return best

    def fg(self, rgb):
        if self.depth == 0 or rgb is None:
            return ""
        if self.depth == 24:
            return f"\x1b[38;2;{rgb[0]};{rgb[1]};{rgb[2]}m"
        if self.depth == 8:
            return f"\x1b[38;5;{rgb_to_256(*rgb)}m"
        return f"\x1b[{self._basic_code(rgb)}m"

    def bg(self, rgb):
        if self.depth == 0 or rgb is None:
            return ""
        if self.depth == 24:
            return f"\x1b[48;2;{rgb[0]};{rgb[1]};{rgb[2]}m"
        if self.depth == 8:
            return f"\x1b[48;5;{rgb_to_256(*rgb)}m"
        return f"\x1b[{self.basic_bg.get(rgb, 44)}m"

    def style(self, text, fg=None, bg=None, bold=False, dim=False):
        if not text:
            return text
        parts = []
        if bold:
            parts.append(self.BOLD)
        if dim:
            parts.append(self.DIM)
        if self.depth > 0:
            if fg is not None:
                parts.append(self.fg(fg))
            if bg is not None:
                parts.append(self.bg(bg))
        if not parts:
            return text
        return "".join(parts) + text + self.RESET

    def link(self, url, label, fg=None, bold=False):
        styled = self.style(label, fg=fg, bold=bold)
        if self.depth == 0:
            return styled
        return f"\x1b]8;;{url}\x07{styled}\x1b]8;;\x07"

    def gradient(self, text, stops=None, bold=False, span=None):
        """Colour text left to right along the brand gradient.

        span=(start, end, total) positions the text inside a wider gradient so
        that stacked lines of different length share the same colour ramp.
        """
        stops = stops or self.brand
        if self.depth == 0 or not text:
            return self.style(text, bold=bold)
        length = len(text)
        start, total = (span[0], span[2]) if span else (0, length)
        denom = max(1, total - 1)
        out = [self.BOLD] if bold else []
        last = None
        for idx, ch in enumerate(text):
            if ch == " ":
                out.append(" ")
                continue
            code = self.fg(lerp_rgb(stops, (start + idx) / denom))
            if code != last:
                out.append(code)
                last = code
            out.append(ch)
        out.append(self.RESET)
        return "".join(out)

    def progress_bar(self, ratio, width, stops=None, fill="━", track="━", track_color=None):
        width = max(4, width)
        clamped = max(0.0, min(1.0, ratio))
        stops = stops or self.brand
        exact = clamped * width
        full = int(exact)
        half_ch = {"━": "╸", "─": "╴"}.get(fill)
        has_half = half_ch is not None and full < width and (exact - full) >= 0.5
        empty = width - full - (1 if has_half else 0)
        out = []
        for idx in range(full + (1 if has_half else 0)):
            ch = half_ch if (has_half and idx == full) else fill
            out.append(self.fg(lerp_rgb(stops, idx / max(1, width - 1))) + ch)
        if empty > 0:
            out.append(self.fg(track_color or self.c_rule) + (track * empty))
        if self.depth > 0:
            out.append(self.RESET)
        return "".join(out)

    def comet_bar(self, width, phase, stops=None, track="─"):
        width = max(4, width)
        seg = max(3, min(12, width // 5))
        travel = max(1, width - seg)
        pos = phase % (2 * travel)
        if pos > travel:
            pos = 2 * travel - pos
        stops = stops or self.brand
        out = []
        if pos > 0:
            out.append(self.fg(self.c_rule) + track * pos)
        for i in range(seg):
            out.append(self.fg(lerp_rgb(stops, i / max(1, seg - 1))) + "━")
        rest = width - pos - seg
        if rest > 0:
            out.append(self.fg(self.c_rule) + track * rest)
        if self.depth > 0:
            out.append(self.RESET)
        return "".join(out)

class I18n:
    def __init__(self, i18n_dir, lang_override=None):
        self.i18n_dir = i18n_dir
        self.lang = lang_override or self._detect_language()
        self.fallback = self._load_file("en")
        self.primary = self.fallback if self.lang == "en" else self._load_file(self.lang)

    def _detect_language(self):
        cfg_home = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
        settings_path = os.path.join(cfg_home, "flux", "settings.json")
        if os.path.isfile(settings_path):
            try:
                with open(settings_path, "r", encoding="utf-8") as fh:
                    data = json.load(fh)
                saved = data.get("general", {}).get("language")
                if isinstance(saved, str) and saved and os.path.isfile(os.path.join(self.i18n_dir, f"{saved}.json")):
                    return saved
            except Exception:
                pass
        locale = os.environ.get("LC_ALL") or os.environ.get("LC_MESSAGES") or os.environ.get("LANG") or ""
        low = locale.lower()
        code = re.split(r"[_.@]", low)[0] if low else ""
        if code == "uk":
            code = "ua"
        elif code == "zh" and re.match(r"^zh_(tw|hk|mo)", low):
            code = "zh_tw"
        if code and os.path.isfile(os.path.join(self.i18n_dir, f"{code}.json")):
            return code
        return "en"

    def _load_file(self, lang):
        path = os.path.join(self.i18n_dir, f"{lang}.json")
        if not os.path.isfile(path):
            return {}
        try:
            with open(path, "r", encoding="utf-8") as fh:
                return json.load(fh)
        except Exception:
            return {}

    def _lookup(self, store, key):
        cur = store
        for part in key.split("."):
            if not isinstance(cur, dict) or part not in cur:
                return None
            cur = cur[part]
        return cur if isinstance(cur, str) else None

    def t(self, key, default=None, **kwargs):
        val = self._lookup(self.primary, key)
        if val is None:
            val = self._lookup(self.fallback, key)
        if val is None:
            val = key if default is None else default
        for k, v in kwargs.items():
            val = val.replace("{" + k + "}", str(v))
        return val


class Terminal:
    def __init__(self):
        self.in_fd = sys.stdin.fileno() if sys.stdin.isatty() else os.open("/dev/tty", os.O_RDONLY)
        self.owns_in = not sys.stdin.isatty()
        self.out_fd = sys.stdout.fileno() if sys.stdout.isatty() else os.open("/dev/tty", os.O_WRONLY)
        self.owns_out = not sys.stdout.isatty()
        self.orig_attrs = None
        self.resized = False
        self.cols = 80
        self.rows = 24
        self.cell_w = 9
        self.cell_h = 18
        self.graphics_proto = "blocks"
        self._last_kitty_placement = None
        self._buf = bytearray()
        self._prev_winch = None
        self.update_size()

    def update_size(self):
        try:
            packed = fcntl.ioctl(self.out_fd, termios.TIOCGWINSZ, b"\x00" * 8)
            rows, cols, xpixel, ypixel = struct.unpack("HHHH", packed)
            if cols > 0 and rows > 0:
                self.cols = cols
                self.rows = rows
                if xpixel > 0 and ypixel > 0:
                    self.cell_w = max(4, xpixel // cols)
                    self.cell_h = max(8, ypixel // rows)
                return
        except Exception:
            pass
        size = shutil.get_terminal_size((80, 24))
        self.cols = size.columns
        self.rows = size.lines

    def detect_graphics(self):
        if os.environ.get("NO_COLOR"):
            self.graphics_proto = "blocks"
            return self.graphics_proto
        term = os.environ.get("TERM", "").lower()
        if term in ("dumb", "linux", "vt100", "vt220", "cons25"):
            self.graphics_proto = "blocks"
            return self.graphics_proto

        reply = bytearray()
        try:
            self.write("\x1b_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\x1b\\\x1b[c")
            deadline = time.monotonic() + 0.08
            while time.monotonic() < deadline:
                rem = max(0.005, deadline - time.monotonic())
                ready, _, _ = select.select([self.in_fd], [], [], rem)
                if not ready:
                    break
                chunk = os.read(self.in_fd, 256)
                if not chunk:
                    break
                reply.extend(chunk)
                if b"\x1b[" in reply and reply.endswith(b"c"):
                    break
        except Exception:
            pass

        text = reply.decode("ascii", errors="ignore")
        if "i=31;OK" in text or "OK\x1b\\" in text:
            self.graphics_proto = "kitty"
            return self.graphics_proto

        da_match = re.search(r"\x1b\[\?([0-9;]+)c", text)
        if da_match and "4" in da_match.group(1).split(";"):
            self.graphics_proto = "sixel"
            return self.graphics_proto

        if os.environ.get("KITTY_WINDOW_ID") or "kitty" in term or os.environ.get("GHOSTTY_RESOURCES_DIR"):
            if not os.environ.get("TMUX"):
                self.graphics_proto = "kitty"
                return self.graphics_proto

        lang_env = (os.environ.get("LC_ALL") or os.environ.get("LC_CTYPE") or os.environ.get("LANG") or "").upper()
        enc = (getattr(sys.stdout, "encoding", "") or "").upper()
        if "UTF" in lang_env or "UTF" in enc:
            self.graphics_proto = "braille"
        else:
            self.graphics_proto = "blocks"
        return self.graphics_proto

    def _on_winch(self, _signum, _frame):
        self.resized = True
        self._last_kitty_placement = None
        self.update_size()

    def enter(self):
        self.orig_attrs = termios.tcgetattr(self.in_fd)
        raw = termios.tcgetattr(self.in_fd)
        raw[0] &= ~(termios.ICRNL | termios.IXON | termios.BRKINT | termios.INPCK | termios.ISTRIP)
        raw[2] |= termios.CS8
        raw[3] &= ~(termios.ECHO | termios.ICANON | termios.IEXTEN | termios.ISIG)
        raw[6][termios.VMIN] = 0
        raw[6][termios.VTIME] = 0
        termios.tcsetattr(self.in_fd, termios.TCSADRAIN, raw)
        self._prev_winch = signal.signal(signal.SIGWINCH, self._on_winch)
        self.update_size()
        self.write("\x1b[?1049h\x1b[?25l\x1b[2J\x1b[H")
        self.detect_graphics()

    def leave(self):
        try:
            if self._last_kitty_placement is not None and LOGO_PIXEL_MOD is not None:
                self.write(LOGO_PIXEL_MOD.build_kitty_clear_seq())
                self._last_kitty_placement = None
            self.write("\x1b[?2026l\x1b[0m\x1b[?25h\x1b[?1049l")
        except Exception:
            pass
        if self.orig_attrs is not None:
            try:
                termios.tcsetattr(self.in_fd, termios.TCSADRAIN, self.orig_attrs)
            except Exception:
                pass
            self.orig_attrs = None
        if self._prev_winch is not None:
            try:
                signal.signal(signal.SIGWINCH, self._prev_winch)
            except Exception:
                pass
            self._prev_winch = None
        if self.owns_in:
            try:
                os.close(self.in_fd)
            except Exception:
                pass
            self.owns_in = False
        if self.owns_out:
            try:
                os.close(self.out_fd)
            except Exception:
                pass
            self.owns_out = False

    def write(self, data):
        raw = data.encode("utf-8", errors="replace")
        view = memoryview(raw)
        sent = 0
        while sent < len(raw):
            try:
                n = os.write(self.out_fd, view[sent:])
                if n <= 0:
                    break
                sent += n
            except BlockingIOError:
                select.select([], [self.out_fd], [], 0.05)

    def render_lines(self, lines, graphic=None):
        parts = ["\x1b[?2026h\x1b[H"]
        total = self.rows
        for idx in range(total):
            line = lines[idx] if idx < len(lines) else ""
            parts.append(f"\x1b[{idx + 1};1H{line}\x1b[K")
        parts.append("\x1b[0m")

        if graphic is not None and graphic[0] == "kitty" and LOGO_PIXEL_MOD is not None and LOGO_MARK is not None:
            _, row, col, gcols, grows = graphic
            placement = (row, col, gcols, grows)
            if placement != self._last_kitty_placement:
                if self._last_kitty_placement is not None:
                    parts.append(LOGO_PIXEL_MOD.build_kitty_clear_seq())
                parts.append(LOGO_MARK.kitty_seq(row, col, gcols, grows))
                self._last_kitty_placement = placement
        else:
            if self._last_kitty_placement is not None and LOGO_PIXEL_MOD is not None:
                parts.append(LOGO_PIXEL_MOD.build_kitty_clear_seq())
                self._last_kitty_placement = None
            if graphic is not None and graphic[0] == "sixel":
                parts.append(graphic[1])

        parts.append("\x1b[?2026l")
        self.write("".join(parts))

    def _fill_buf(self, timeout):
        try:
            ready, _, _ = select.select([self.in_fd], [], [], timeout)
        except InterruptedError:
            return False
        if not ready:
            return False
        try:
            chunk = os.read(self.in_fd, 64)
        except (BlockingIOError, InterruptedError):
            return False
        if not chunk:
            return False
        self._buf.extend(chunk)
        return True

    def read_key(self, timeout=0.05):
        if not self._buf:
            if not self._fill_buf(timeout):
                return None
        b0 = self._buf[0]
        if b0 == 0x1B:
            if len(self._buf) == 1:
                self._fill_buf(0.025)
            if len(self._buf) == 1:
                del self._buf[0]
                return "ESC"
            b1 = self._buf[1]
            if b1 in (ord("["), ord("O")):
                if len(self._buf) < 3:
                    self._fill_buf(0.025)
                if len(self._buf) >= 3:
                    b2 = self._buf[2]
                    if b2 == ord("A"):
                        del self._buf[:3]
                        return "UP"
                    if b2 == ord("B"):
                        del self._buf[:3]
                        return "DOWN"
                    if b2 == ord("C"):
                        del self._buf[:3]
                        return "RIGHT"
                    if b2 == ord("D"):
                        del self._buf[:3]
                        return "LEFT"
                    if b2 == ord("Z"):
                        del self._buf[:3]
                        return "SHIFT_TAB"
                    if b2 == ord("H"):
                        del self._buf[:3]
                        return "HOME"
                    if b2 == ord("F"):
                        del self._buf[:3]
                        return "END"
                    if b1 == ord("[") and b2 in (ord("1"), ord("3"), ord("4"), ord("5"), ord("6"), ord("7"), ord("8")):
                        if len(self._buf) < 4:
                            self._fill_buf(0.025)
                        if len(self._buf) >= 4 and self._buf[3] == ord("~"):
                            del self._buf[:4]
                            return {
                                ord("1"): "HOME",
                                ord("3"): "DELETE",
                                ord("4"): "END",
                                ord("5"): "PGUP",
                                ord("6"): "PGDN",
                                ord("7"): "HOME",
                                ord("8"): "END",
                            }.get(b2, "ESC")
                end = 2
                while end < len(self._buf) and not (0x40 <= self._buf[end] <= 0x7E):
                    end += 1
                del self._buf[: min(len(self._buf), end + 1)]
                return "ESC"
            del self._buf[0]
            return "ESC"

        del self._buf[0]
        if b0 == 0x03:
            return "CTRL_C"
        if b0 in (0x0D, 0x0A):
            return "ENTER"
        if b0 == 0x09:
            return "TAB"
        if b0 in (0x7F, 0x08):
            return "BACKSPACE"
        if b0 == 0x20:
            return "SPACE"
        if b0 < 0x20:
            return None
        if b0 < 0x80:
            return chr(b0)

        need = 1
        if (b0 & 0xE0) == 0xC0:
            need = 2
        elif (b0 & 0xF0) == 0xE0:
            need = 3
        elif (b0 & 0xF8) == 0xF0:
            need = 4
        raw = bytearray([b0])
        while len(raw) < need:
            if not self._buf and not self._fill_buf(0.02):
                break
            if self._buf:
                raw.append(self._buf.pop(0))
        try:
            return raw.decode("utf-8")
        except UnicodeDecodeError:
            return None


@dataclasses.dataclass
class StepItem:
    id: str
    label: str
    status: str = "pending"
    duration: float = 0.0
    sub_ratio: float = -1.0
    sub_text: str = ""
    weight: float = 1.0


@dataclasses.dataclass
class InstallerState:
    preview: bool
    auth_demo: bool
    project_root: str
    modules_dir: str
    repo_slug: str
    install_state: str
    old_version: str
    target_version: str
    target_commit: str
    old_commit: str
    user_name: str
    os_name: str
    cpu_info: str
    gpu_info: str
    telemetry_id: str
    enable_telemetry: bool
    opt_sddm: bool
    replace_dm: bool
    sddm_wayland: bool
    install_full_wallpapers: bool
    selected_compositors: list
    detected_compositor_label: str
    multiple_compositors_detected: bool
    unsupported_compositor_detected: bool
    current_dm: str
    compositor_installed: dict
    required_pkgs: list
    pm_extra_pkgs: list
    sddm_pkgs: list
    sddm_needs_weston: bool
    package_installed: dict
    is_reinstall: bool = False
    do_uninstall: bool = False
    failed_pkgs: list = dataclasses.field(default_factory=list)
    optional_catalog: list = dataclasses.field(default_factory=list)
    optional_selected: list = dataclasses.field(default_factory=list)
    action_result: str = "exit"
    log_path: str = ""

    def active_packages(self):
        pkgs = list(self.required_pkgs)
        for comp in self.selected_compositors:
            pkg = "mangowm" if comp == "mango" else comp
            if pkg not in pkgs:
                pkgs.append(pkg)
        if self.opt_sddm:
            for pkg in self.sddm_pkgs:
                if pkg not in pkgs:
                    pkgs.append(pkg)
            if self.sddm_wayland and self.sddm_needs_weston and "weston" not in pkgs:
                pkgs.append("weston")
        for pkg in self.pm_extra_pkgs:
            if pkg not in pkgs:
                pkgs.append(pkg)
        for pkg in self.optional_selected + self.optional_support_packages():
            if pkg not in pkgs:
                pkgs.append(pkg)
        return pkgs

    def optional_names(self):
        return [p["name"] for cat in self.optional_catalog for p in cat["packages"]]

    def optional_entry(self, name):
        return next((p for cat in self.optional_catalog for p in cat["packages"] if p["name"] == name), None)

    def optional_requires(self, name):
        entry = self.optional_entry(name)
        return [r for r in entry["requires"] if self.optional_entry(r)] if entry else []

    def agents_selected(self):
        return any((self.optional_entry(n) or {}).get("engram") for n in self.optional_selected)

    def optional_support_packages(self):
        """What the picked apps need without being apps themselves, as
        optional_support_pkgs in deps.sh: engram-bin for the agents that use
        the system Engram (Gentle Shell brings its own), Node and npm for an npm
        app that is not installed yet."""
        entries = [e for e in map(self.optional_entry, self.optional_selected) if e]
        support = []
        if any(e["engram"] and e["engram"] != "gentle-shell" for e in entries):
            support.append("engram-bin")
        if any(e["npm"] and not self.package_installed.get(e["check"], False) for e in entries):
            support.extend(["nodejs", "npm"])
        return support


def kernel_update_pending(root="/"):
    """True when the running kernel's modules are gone from disk.

    A full upgrade can replace the running kernel. Until a reboot it cannot
    load modules such as uhid, so Bluetooth keyboards connect but do not type.
    """
    mods = os.path.join(root, "usr", "lib", "modules")
    if not os.path.isdir(mods):
        return False
    return not os.path.isdir(os.path.join(mods, os.uname().release))


def build_preview_state(project_root, state_mode, auth_demo):
    version_file = os.path.join(project_root, "version.txt")
    target_version = "2.4.0"
    if os.path.isfile(version_file):
        try:
            with open(version_file, "r", encoding="utf-8") as fh:
                val = fh.read().strip()
                if val:
                    target_version = val
        except Exception:
            pass
    required = list(DEFAULT_REQUIRED_PKGS)
    simulated_missing = {"quickshell", "matugen", "satty", "gpu-screen-recorder", "adw-gtk-theme", "sddm"}
    pkg_status = {pkg: (pkg not in simulated_missing) for pkg in required}
    for comp in ("hyprland", "niri", "sway", "mangowm", "umbriel"):
        pkg_status[comp] = comp in ("hyprland", "niri")
    sddm_pkgs = ["sddm", "qt6-declarative", "qt6-svg"]
    for pkg in sddm_pkgs:
        pkg_status[pkg] = pkg != "sddm"
    pkg_status["weston"] = False
    optional_catalog = load_optional_catalog(project_root)
    simulated_optional_installed = {"firefox", "neovim", "mpv", "btop"}
    for cat in optional_catalog:
        for pkg in cat["packages"]:
            pkg_status[pkg["check"]] = pkg["check"] in simulated_optional_installed
    user_name = os.environ.get("USER") or "flux"
    return InstallerState(
        preview=True,
        auth_demo=auth_demo,
        project_root=project_root,
        modules_dir=os.path.join(project_root, "install", "modules"),
        repo_slug=os.environ.get("REPO_SLUG", "oarpy/flux"),
        install_state=state_mode,
        old_version="0.0.9" if state_mode == "current" else "0.0.1",
        target_version=target_version,
        target_commit="9a311fd",
        old_commit="6bf19be" if state_mode == "current" else "",
        user_name=user_name,
        os_name="Arch Linux",
        cpu_info="AMD Ryzen 9 7950X 16-Core Processor",
        gpu_info="AMD Radeon RX 7900 XTX",
        telemetry_id="00000000-0000-0000-0000-000000000000",
        enable_telemetry=True,
        opt_sddm=True,
        replace_dm=False,
        sddm_wayland=True,
        install_full_wallpapers=True,
        selected_compositors=["hyprland"],
        detected_compositor_label="hyprland",
        multiple_compositors_detected=False,
        unsupported_compositor_detected=False,
        current_dm="gdm",
        compositor_installed={
            "hyprland": True,
            "niri": True,
            "sway": False,
            "mango": False,
            "umbriel": False,
        },
        required_pkgs=required,
        pm_extra_pkgs=[],
        sddm_pkgs=sddm_pkgs,
        sddm_needs_weston=False,
        package_installed=pkg_status,
        optional_catalog=optional_catalog,
    )


def load_real_state(context_path):
    with open(context_path, "r", encoding="utf-8") as fh:
        d = json.load(fh)
    catalog = load_optional_catalog(d["project_root"])
    catalog_names = {p["name"] for cat in catalog for p in cat["packages"]}
    return InstallerState(
        preview=False,
        auth_demo=False,
        project_root=d["project_root"],
        modules_dir=d["modules_dir"],
        repo_slug=d.get("repo_slug", "oarpy/flux"),
        install_state=d.get("install_state", "fresh"),
        old_version=d.get("old_version", ""),
        target_version=d.get("target_version", "2.0.0"),
        target_commit=d.get("target_commit", "unknown"),
        old_commit=d.get("old_commit", ""),
        user_name=d.get("user_name", ""),
        os_name=d.get("os_name", ""),
        cpu_info=d.get("cpu_info", ""),
        gpu_info=d.get("gpu_info", ""),
        telemetry_id=d.get("telemetry_id", ""),
        enable_telemetry=bool(d.get("enable_telemetry", True)),
        opt_sddm=bool(d.get("opt_sddm", True)),
        replace_dm=bool(d.get("replace_dm", False)),
        sddm_wayland=bool(d.get("sddm_wayland", False)),
        install_full_wallpapers=bool(d.get("install_full_wallpapers", True)),
        selected_compositors=list(d.get("selected_compositors", [])),
        detected_compositor_label=d.get("detected_compositor_label", ""),
        multiple_compositors_detected=bool(d.get("multiple_compositors_detected", False)),
        unsupported_compositor_detected=bool(d.get("unsupported_compositor_detected", False)),
        current_dm=d.get("current_dm", ""),
        compositor_installed=dict(d.get("compositor_installed", {})),
        required_pkgs=list(d.get("required_pkgs", DEFAULT_REQUIRED_PKGS)),
        pm_extra_pkgs=list(d.get("pm_extra_pkgs", [])),
        sddm_pkgs=list(d.get("sddm_pkgs", ["sddm", "qt6-declarative", "qt6-svg"])),
        sddm_needs_weston=bool(d.get("sddm_needs_weston", False)),
        package_installed=dict(d.get("package_installed", {})),
        optional_catalog=catalog,
        optional_selected=[p for p in d.get("optional_selected", []) if p in catalog_names],
    )


class PreviewSimulator:
    def __init__(self, state, mode):
        self.state = state
        self.mode = mode
        self.step_scripts = self._build_scripts()

    def _build_scripts(self):
        if self.mode == "uninstall":
            return {
                "uninstall_stop": [
                    (0.20, "[ INFO ] Stopping fluxd...", -1, ""),
                    (0.25, "[ INFO ] Stopping serpantinum-core, audio, and gamma daemons...", -1, ""),
                    (0.20, "[ OK ] All Flux services stopped.", -1, ""),
                ],
                "uninstall_reset": [
                    (0.20, "[ INFO ] Restoring GTK, Qt, and Kitty theme configs...", -1, ""),
                    (0.25, "[ INFO ] Resetting color-scheme and environment.d entries...", -1, ""),
                    (0.20, "[ OK ] System defaults restored.", -1, ""),
                ],
                "uninstall_remove": [
                    (0.22, "[ INFO ] Removing /usr/local/bin/fluxsh links...", -1, ""),
                    (0.24, "[ INFO ] Removing SDDM Material You theme and PAM rule...", -1, ""),
                    (0.24, "[ INFO ] Cleaning ~/.local/share/flux and cache...", -1, ""),
                    (0.20, "[ OK ] Flux has been uninstalled.", -1, ""),
                ],
            }

        missing = [p for p in self.state.active_packages() if not self.state.package_installed.get(p, False)]
        if not missing:
            missing = ["quickshell", "matugen", "satty"]
        dep_events = [(0.22, f"[ INFO ] Found {len(missing)} missing packages to install.", 0.05, "resolving")]
        for idx, pkg in enumerate(missing, 1):
            frac = 0.08 + (idx / (len(missing) + 1)) * 0.78
            dep_events.append((0.28, f":: Installing {pkg} ({idx}/{len(missing)})...", frac, f"{pkg} ({idx}/{len(missing)})"))
            dep_events.append((0.18, f"[ OK ] Successfully installed {pkg}", frac + 0.03, f"{pkg} ({idx}/{len(missing)})"))
        dep_events.append((0.25, "[ INFO ] Downloading Iosevka Nerd Font...", 0.92, "Iosevka Nerd Font"))
        dep_events.append((0.20, "[ OK ] Font cache and Qt icon theme configured.", 1.0, ""))

        wp_total = 24 if self.state.install_full_wallpapers else 3
        wp_events = [(0.24, "[ INFO ] Downloading wallpaper pack...", 0.05, "downloading")]
        step_inc = max(1, wp_total // 6)
        for cur in range(step_inc, wp_total + 1, step_inc):
            c = min(cur, wp_total)
            wp_events.append((0.18, f"[ INFO ] Installing wallpapers ({c}/{wp_total})", c / wp_total, f"{c}/{wp_total}"))
        if wp_total % step_inc != 0:
            wp_events.append((0.15, f"[ INFO ] Installing wallpapers ({wp_total}/{wp_total})", 1.0, f"{wp_total}/{wp_total}"))

        comps = ", ".join(self.state.selected_compositors) or "hyprland"
        return {
            "prepare": [
                (0.25, "[ INFO ] Checking environment and release metadata...", -1, ""),
                (0.20, f"[ OK ] Target release {self.state.target_version} ({self.state.target_commit}) verified.", -1, ""),
            ],
            "migrate": [
                (0.25, "[ INFO ] Stopping legacy shell watchers...", -1, ""),
                (0.30, f"[ OK ] Backed up legacy configs for {comps}.", -1, ""),
            ],
            "backup": [
                (0.28, f"[ INFO ] Creating timestamped backup for {comps}...", -1, ""),
                (0.20, "[ OK ] Existing compositor configurations preserved.", -1, ""),
            ],
            "deps": dep_events,
            "ski": [
                (0.28, "[ INFO ] Fetching latest Ski release archive...", 0.35, "downloading"),
                (0.24, "[ INFO ] Verifying SHA256SUMS checksum...", 0.72, "verifying"),
                (0.22, "[ OK ] Installed Ski 0.9.4", 1.0, ""),
            ],
            "audio": [
                (0.26, "[ INFO ] Fetching serpantinum-audio prebuilt release...", 0.40, "downloading"),
                (0.26, "[ OK ] Installed Flux audio engine 0.4.2", 1.0, ""),
            ],
            "gamma": [
                (0.24, "[ INFO ] Fetching serpantinum-gamma prebuilt release...", 0.45, "downloading"),
                (0.22, "[ OK ] Installed Flux blue light filter 0.3.1", 1.0, ""),
            ],
            "core": [
                (0.24, "[ INFO ] Fetching serpantinum-core prebuilt release...", 0.45, "downloading"),
                (0.22, "[ OK ] Installed Flux core services 0.5.0", 1.0, ""),
            ],
            "todo": [
                (0.20, "[ INFO ] Fetching flux-todo prebuilt release...", 0.45, "downloading"),
                (0.18, "[ OK ] Installed Flux tasks 0.1.0", 1.0, ""),
            ],
            "agents": [
                (0.22, "[ INFO ] Connecting Claude Code to Engram...", 0.40, "Claude Code"),
                (0.20, "[ OK ] Claude Code remembers across sessions with Engram.", 1.0, ""),
            ],
            "deploy": [
                (0.24, "[ INFO ] Deploying shell binaries and Quickshell modules...", 0.35, "shell"),
                (0.28, f"[ INFO ] Deploying compositor configs ({comps})...", 0.75, comps),
                (0.20, "[ OK ] PAM service and CLI symlinks updated.", 1.0, ""),
            ],
            "sddm": [
                (0.24, "[ INFO ] Installing Material You SDDM theme...", 0.40, "theme"),
                (0.24, f"[ INFO ] Writing /etc/sddm.conf.d/10-material-you.conf ({'wayland' if self.state.sddm_wayland else 'x11'})...", 0.75, "config"),
                (0.20, "[ OK ] SDDM Material You theme installed and service enabled.", 1.0, ""),
            ],
            "wallpapers": wp_events,
            "config": [
                (0.22, "[ INFO ] Merging ~/.config/flux/settings.json...", 0.33, "settings"),
                (0.24, "[ INFO ] Configuring Ski XDG portal and MIME defaults...", 0.66, "portals"),
                (0.24, "[ OK ] PipeWire, NetworkManager, and power-profiles-daemon ready.", 1.0, ""),
            ],
            "finalize": [
                (0.22, "[ INFO ] Writing version state metadata...", -1, ""),
                (0.20, f"[ OK ] Flux {self.state.target_version} ready.", -1, ""),
            ],
        }


class InstallerTUI:
    def __init__(self, state, i18n, term=None, logo_mode="auto"):
        self.state = state
        self.i18n = i18n
        self.theme = Theme()
        self.term = term or Terminal()
        self.logo_mode = logo_mode
        self._pending_graphic = None
        self._sixel_cache = {}
        self._logo_cache = {}

        self.screen = "main"
        self.main_focus_section = "config"
        self.main_config_idx = 0
        self.main_action_idx = 0

        self.toast_text = ""
        self.toast_kind = "info"
        self.toast_until = 0.0

        self.pkg_tab = 0
        self.pkg_cursor = 0
        self.pkg_scroll = 0
        self.pkg_query = ""
        self.pkg_searching = False

        self.comp_cursor = 0
        self.sddm_cursor = 0
        self.uninstall_cursor = 0

        self.auth_password = ""
        self.auth_error = ""
        self.auth_busy = False
        self.auth_next_mode = "install"
        self.sudo_password = ""
        self.sudo_keepalive_stop = threading.Event()
        self.sudo_keepalive_thread = None

        self.run_mode = "install"
        self.steps = []
        self.active_step_idx = 0
        self.display_progress = 0.0
        self.run_started_at = 0.0
        self.run_total_duration = 0.0
        self.log_lines = collections.deque(maxlen=400)
        self.log_expanded = False
        self.log_scroll = 0
        self.spinner_idx = 0
        self.last_spinner_tick = 0.0
        self.step_failed = False
        self.fail_btn_idx = 0
        self.waiting_input = False
        self.input_buffer = ""
        self.input_masked = False
        self.fast_forward = False
        self.complete_btn_idx = 0

        self.failed_pkgs_file = ""
        self.install_log_file = ""

    def t(self, key, **kwargs):
        return self.i18n.t(key, **kwargs)

    def set_toast(self, text, kind="info", duration=3.0):
        self.toast_text = text
        self.toast_kind = kind
        self.toast_until = time.monotonic() + duration

    def active_toast(self):
        if self.toast_text and time.monotonic() < self.toast_until:
            return self.toast_text, self.toast_kind
        self.toast_text = ""
        return "", "info"

    def main_actions(self):
        if self.state.install_state == "current":
            return [
                ("update", self.t("installer.ui.menu_update"), "primary"),
                ("reinstall", self.t("installer.ui.menu_reinstall"), "warn"),
                ("uninstall", self.t("installer.ui.menu_uninstall"), "danger"),
                ("exit", self.t("installer.ui.menu_exit"), "subtle"),
            ]
        return [
            ("install", self.t("installer.ui.menu_install"), "primary"),
            ("exit", self.t("installer.ui.menu_exit"), "subtle"),
        ]

    def sddm_rows(self):
        rows = ["install"]
        if self.state.current_dm and self.state.current_dm != "sddm":
            rows.append("replace")
        rows.append("wayland")
        rows.append("done")
        return rows

    def filtered_packages(self):
        active = self.state.active_packages()
        q = self.pkg_query.strip().lower()
        out = []
        for pkg in active:
            installed = bool(self.state.package_installed.get(pkg, False))
            if self.pkg_tab == 1 and installed:
                continue
            if self.pkg_tab == 2 and not installed:
                continue
            if q and q not in pkg.lower():
                continue
            out.append((pkg, installed))
        return out

    def optional_rows(self):
        """Category headers followed by their packages, filtered by the search query."""
        q = self.pkg_query.strip().lower()
        rows = []
        for cat in self.state.optional_catalog:
            label = self.tr(f"installer.ui.optional_category.{cat['id']}", cat["label"])
            matches = [p for p in cat["packages"] if not q or q in p["name"].lower() or q in p["label"].lower()]
            if not matches:
                continue
            rows.append({"kind": "header", "label": label})
            for p in matches:
                rows.append({
                    "kind": "pkg",
                    "name": p["name"],
                    "label": p["label"],
                    "aur": p["aur"],
                    "installed": bool(self.state.package_installed.get(p["check"], False)),
                    "selected": p["name"] in self.state.optional_selected,
                })
        return rows

    def pkg_item_count(self):
        if self.pkg_tab == PKG_TAB_OPTIONAL:
            return sum(1 for r in self.optional_rows() if r["kind"] == "pkg")
        return len(self.filtered_packages())

    def toggle_optional_at_cursor(self):
        pkgs = [r for r in self.optional_rows() if r["kind"] == "pkg"]
        if not (0 <= self.pkg_cursor < len(pkgs)):
            return
        row = pkgs[self.pkg_cursor]
        if row["installed"]:
            return
        selected = self.state.optional_selected
        if row["selected"]:
            # Dropping an app drops what can't run without it (Gentle Shell
            # Desktop without Gentle Shell).
            drop = {row["name"]} | {n for n in selected if row["name"] in self.state.optional_requires(n)}
            selected[:] = [n for n in selected if n not in drop]
        else:
            selected.append(row["name"])
            for dep in self.state.optional_requires(row["name"]):
                entry = self.state.optional_entry(dep)
                if dep not in selected and not self.state.package_installed.get(entry["check"], False):
                    selected.append(dep)

    def toggle_compositor(self, comp_id):
        if comp_id in self.state.selected_compositors:
            self.state.selected_compositors.remove(comp_id)
        else:
            self.state.selected_compositors.append(comp_id)


    # ------------------------------------------------------------------
    # Shared visual building blocks
    # ------------------------------------------------------------------

    def tr(self, key, default, **kwargs):
        return self.i18n.t(key, default=default, **kwargs)

    def frame_box(self, inner_lines, width, border_color=None, title=None, right_badge=None):
        th = self.theme
        bc = border_color or th.c_rule
        inner_w = max(10, width - 2)
        if title or right_badge:
            left_part = f" {title} " if title else ""
            right_part = f" {right_badge} " if right_badge else ""
            avail = inner_w - 2
            if display_width(left_part) + display_width(right_part) > avail:
                right_part = ""
                left_part = truncate_styled(left_part, avail)
            fill = max(0, avail - display_width(left_part) - display_width(right_part))
            top = th.style("╭─", fg=bc) + left_part + th.style("─" * fill, fg=bc) + right_part + th.style("─╮", fg=bc)
        else:
            top = th.style("╭" + ("─" * inner_w) + "╮", fg=bc)
        bot = th.style("╰" + ("─" * inner_w) + "╯", fg=bc)
        vbar = th.style("│", fg=bc)
        out = [top]
        for line in inner_lines:
            if line == "__SEP__":
                out.append(th.style("├" + ("─" * inner_w) + "┤", fg=bc))
            else:
                out.append(vbar + pad_right(line, inner_w) + vbar)
        out.append(bot)
        return out

    def too_small_canvas(self, min_cols, min_rows):
        cols, rows = self.term.cols, self.term.rows
        self._pending_graphic = None
        msg = self.t("installer.ui.terminal_too_small", cols=min_cols, rows=min_rows)
        wrapped = wrap_plain(msg, max(10, cols - 4))
        top_pad = max(0, (rows - len(wrapped)) // 2)
        canvas = [""] * top_pad
        for ln in wrapped:
            canvas.append(center_styled(self.theme.style(ln, fg=self.theme.c_warn, bold=True), cols))
        return canvas[:rows]

    def render_centered(self, box_lines, footer_line=""):
        return self.render_centered_block(box_lines, display_width(box_lines[0]) if box_lines else 0, footer_line)

    def render_centered_block(self, content_lines, width, footer_line="", graphic_spec=None, graphic_pos=(0, 0)):
        cols = self.term.cols
        rows = self.term.rows
        if cols < MIN_COLS or rows < MIN_ROWS:
            return self.too_small_canvas(MIN_COLS, MIN_ROWS)
        content_lines = list(content_lines)[: max(0, rows - (1 if footer_line else 0))]
        total_h = len(content_lines) + (1 if footer_line else 0)
        top_pad = max(0, (rows - total_h) // 2)
        left_pad_len = max(0, (cols - width) // 2)
        self._pending_graphic = self._build_graphic_payload(graphic_spec, top_pad, left_pad_len, graphic_pos)
        left_pad = " " * left_pad_len
        canvas = [""] * top_pad
        for ln in content_lines:
            canvas.append(left_pad + ln if ln else "")
        if footer_line and len(canvas) < rows:
            canvas.append(center_styled(footer_line, cols))
        return canvas

    def render_key_hints(self, pairs, max_width=None):
        th = self.theme
        max_width = max_width or max(20, self.term.cols - 2)
        chunks = []
        for k, desc in pairs:
            chunk = th.style(k, fg=th.c_accent, bold=True) + " " + th.style(desc, fg=th.c_muted)
            trial = "   ".join(chunks + [chunk])
            if display_width(trial) > max_width:
                break
            chunks.append(chunk)
        return "   ".join(chunks)

    def render_pill_toggle(self, is_first_active, first_label, second_label, focused=False):
        th = self.theme
        on, off = ("●", "○")
        if is_first_active:
            left = th.style(f"{on} {first_label}", fg=th.c_accent, bold=True)
            right = th.style(f"{off} {second_label}", fg=th.c_dim)
        else:
            left = th.style(f"{off} {first_label}", fg=th.c_dim)
            right = th.style(f"{on} {second_label}", fg=th.c_violet, bold=True)
        return left + "  " + right

    def render_button(self, label, variant, focused, prefix=""):
        th = self.theme
        text = f" {prefix}{label} "
        colors = {
            "primary": th.c_accent,
            "accent": th.c_accent,
            "warn": th.c_warn,
            "danger": th.c_danger,
            "subtle": th.c_muted,
        }
        col = colors.get(variant, th.c_accent)
        if focused:
            if th.depth == 0:
                return th.style(f"[{text}]", bold=True)
            return th.style(text, fg=th.c_dark_fg, bg=col, bold=True)
        pad = " " if th.depth == 0 else ""
        return pad + th.style(text, fg=col if variant != "subtle" else th.c_muted) + pad

    def selection_row(self, focused, body, width):
        th = self.theme
        marker = th.style("▌ ", fg=th.c_accent, bold=True) if focused else "  "
        return pad_right(marker + body, width)

    def rule_line(self, width, label=None, right=None, color=None):
        th = self.theme
        c = color or th.c_rule
        if not label and not right:
            return th.style("─" * max(0, width), fg=c)
        left = (th.style("── ", fg=c) + label + " ") if label else ""
        right_s = (" " + right + th.style(" ──", fg=c)) if right else ""
        fill = width - display_width(left) - display_width(right_s)
        if fill < 2 and right_s:
            right_s = ""
            fill = width - display_width(left)
        if fill < 1:
            return truncate_styled(left, width)
        return left + th.style("─" * fill, fg=c) + right_s

    def split_line(self, left, right, width):
        gap = width - display_width(left) - display_width(right)
        if gap < 1:
            left = truncate_styled(left, max(1, width - display_width(right) - 1))
            gap = max(1, width - display_width(left) - display_width(right))
            if display_width(left) + gap + display_width(right) > width:
                return truncate_styled(left, width)
        return left + (" " * gap) + right

    def distro_line(self):
        th = self.theme
        name = (self.state.os_name or "Arch Linux").strip()
        line = th.style("◆ ", fg=th.c_accent) + name
        if "arch" not in name.lower():
            line += th.style(" · Arch Linux", fg=th.c_muted)
        return line

    def version_line(self):
        th = self.theme
        target = th.style(f"v{self.state.target_version}", fg=th.c_accent, bold=True)
        commit = th.style(f" {self.state.target_commit}", fg=th.c_dim) if self.state.target_commit else ""
        if self.state.install_state == "current":
            mode = th.style(self.t("installer.ui.mode_current"), fg=th.c_violet, bold=True)
            if self.state.old_version:
                old = th.style(f"v{self.state.old_version}", fg=th.c_muted) + th.style(" → ", fg=th.c_dim)
                return mode + th.style("  ", fg=None) + old + target + commit
            return mode + "  " + target + commit
        if self.state.install_state == "legacy":
            return th.style(self.t("installer.ui.mode_legacy"), fg=th.c_warn, bold=True) + "  " + target + commit
        return th.style(self.t("installer.ui.mode_fresh"), fg=th.c_violet, bold=True) + "  " + target + commit

    def compositor_names(self):
        return ", ".join(dict(COMPOSITORS).get(c, c.title()) for c in self.state.selected_compositors)

    def effective_logo_mode(self):
        if self.logo_mode != "auto":
            mode = self.logo_mode
        else:
            mode = getattr(self.term, "graphics_proto", "braille")
        if mode == "none":
            return mode
        if mode in ("kitty", "sixel") and LOGO_MARK is None:
            mode = "braille"
        if mode == "braille" and self.theme.depth == 0:
            mode = "blocks"
        return mode

    def cell_aspect(self):
        cw = getattr(self.term, "cell_w", 9) or 9
        ch = getattr(self.term, "cell_h", 18) or 18
        return max(1.2, min(3.0, ch / cw))

    def logo_block(self, max_rows, max_cols):
        if LOGO_MARK is None or max_rows < 4 or max_cols < 6:
            return [], None, 0
        mode = self.effective_logo_mode()
        if mode == "none":
            return [], None, 0
        cols, rows = LOGO_MARK.fit(max_cols, max_rows, self.cell_aspect())
        if cols < 4 or rows < 3:
            return [], None, 0
        if mode in ("kitty", "sixel"):
            cell_w = getattr(self.term, "cell_w", 9)
            cell_h = getattr(self.term, "cell_h", 18)
            return [" " * cols] * rows, (mode, cols, rows, cols * cell_w, rows * cell_h), cols
        key = (mode, cols, rows, self.theme.depth)
        if key not in self._logo_cache:
            if mode == "braille":
                lines = LOGO_MARK.render_braille(cols, rows, depth=self.theme.depth, stops=self.theme.brand)
            else:
                lines = LOGO_MARK.render_blocks(cols, rows, depth=self.theme.depth, stops=self.theme.brand)
            self._logo_cache[key] = lines
        return self._logo_cache[key], None, cols

    def pick_wordmark(self, max_w, max_rows, meta_count):
        for wm in WORDMARKS[:-1]:
            gap = 1 if len(wm) >= 3 else 0
            if len(wm[0]) <= max_w and len(wm) + gap + meta_count <= max_rows:
                return wm, gap
        return WORDMARK_XS, 0

    def build_header_lockup(self, block_w, max_rows, meta_lines, allow_logo=True):
        th = self.theme
        max_rows = max(1, max_rows)
        meta_lines = list(meta_lines)[: max(0, max_rows - 1)]
        wm, gap_rows = self.pick_wordmark(block_w, max_rows, len(meta_lines))
        if wm is WORDMARK_XS:
            spaced = th.gradient(wm[0], bold=True)
            right_block = [spaced] + meta_lines
        else:
            right_block = [th.gradient(row, bold=True) for row in wm] + ([""] * gap_rows) + meta_lines
        right_block = right_block[:max_rows]
        right_w = max(display_width(ln) for ln in right_block)

        logo_lines, graphic_spec, logo_w = [], None, 0
        gap = 3
        if allow_logo and len(right_block) >= 4:
            room = block_w - min(right_w, block_w) - gap
            logo_lines, graphic_spec, logo_w = self.logo_block(len(right_block), min(room, len(right_block) * 3))
            if logo_lines and logo_w + gap + len(wm[0]) > block_w:
                logo_lines, graphic_spec, logo_w = [], None, 0

        if not logo_lines:
            lockup_w = min(block_w, right_w)
            margin = " " * max(0, (block_w - lockup_w) // 2)
            return [margin + truncate_styled(ln, lockup_w) for ln in right_block], None, (0, 0)

        avail_right = max(10, block_w - logo_w - gap)
        right_w = min(right_w, avail_right)
        lockup_w = logo_w + gap + right_w
        left_margin = max(0, (block_w - lockup_w) // 2)
        total_rows = max(len(logo_lines), len(right_block))
        logo_top = (total_rows - len(logo_lines)) // 2
        right_top = (total_rows - len(right_block)) // 2
        out = []
        prefix = " " * left_margin
        spacer = " " * gap
        for i in range(total_rows):
            li = i - logo_top
            ri = i - right_top
            l_part = pad_right(logo_lines[li], logo_w) if 0 <= li < len(logo_lines) else (" " * logo_w)
            r_part = truncate_styled(right_block[ri], right_w) if 0 <= ri < len(right_block) else ""
            out.append(prefix + l_part + spacer + r_part)
        return out, graphic_spec, (left_margin, logo_top)

    def _build_graphic_payload(self, graphic_spec, top_pad, left_pad_len, graphic_pos):
        if graphic_spec is None or LOGO_MARK is None:
            return None
        mode, gcols, grows, px_w, px_h = graphic_spec
        col_off, row_off = graphic_pos
        row = top_pad + row_off + 1
        col = max(1, 1 + left_pad_len + col_off)
        if mode == "kitty":
            return ("kitty", row, col, gcols, grows)
        if mode == "sixel":
            skey = (px_w, px_h, row, col)
            if skey not in self._sixel_cache:
                self._sixel_cache[skey] = LOGO_MARK.sixel_seq(px_w, px_h, row, col, stops=self.theme.brand)
            return ("sixel", self._sixel_cache[skey])
        return None

    # ------------------------------------------------------------------
    # Welcome / configuration screen
    # ------------------------------------------------------------------

    def main_config_rows(self):
        th = self.theme
        active_pkgs = self.state.active_packages()
        missing_count = sum(1 for p in active_pkgs if not self.state.package_installed.get(p, False))
        pkg_meta = th.style(self.t("installer.ui.pkg_count_short", count=len(active_pkgs)), fg=th.c_muted) + th.style(" · ", fg=th.c_dim)
        if missing_count > 0:
            pkg_meta += th.style(self.t("installer.ui.status_missing_count", missing=missing_count), fg=th.c_warn, bold=True)
        else:
            pkg_meta += th.style(self.t("installer.ui.status_all_installed"), fg=th.c_success)
        if self.state.optional_selected:
            pkg_meta += th.style(" · ", fg=th.c_dim) + th.style(
                self.tr("installer.ui.optional_count", "{count} optional", count=len(self.state.optional_selected)),
                fg=th.c_violet, bold=True,
            )

        if self.state.selected_compositors:
            comp_meta = th.style(self.compositor_names(), fg=th.c_accent, bold=True)
        else:
            comp_meta = th.style(f"✕ {self.t('installer.ui.status_none_selected')}", fg=th.c_danger, bold=True)

        if self.state.opt_sddm:
            backend = self.t("installer.ui.status_wayland") if self.state.sddm_wayland else self.t("installer.ui.status_x11")
            sddm_meta = th.style(f"● {self.t('installer.ui.status_enabled')}", fg=th.c_success, bold=True) + th.style(f" · {backend}", fg=th.c_muted)
        else:
            sddm_meta = th.style(f"○ {self.t('installer.ui.status_disabled')}", fg=th.c_dim)

        return [
            (self.t("installer.ui.packages_row"), pkg_meta, f"{self.t('installer.ui.action_inspect')} ›"),
            (self.t("installer.ui.compositors_row"), comp_meta, f"{self.t('installer.ui.action_configure')} ›"),
            (self.t("installer.ui.menu_sddm"), sddm_meta, f"{self.t('installer.ui.action_configure')} ›"),
            (
                self.t("installer.ui.menu_wallpapers"),
                self.render_pill_toggle(self.state.install_full_wallpapers, self.t("installer.ui.status_full_pack"), self.t("installer.ui.status_random_pack")),
                self.t("installer.ui.action_toggle"),
            ),
            (
                self.t("installer.ui.menu_telemetry"),
                self.render_pill_toggle(self.state.enable_telemetry, self.t("installer.ui.status_enabled"), self.t("installer.ui.status_disabled")),
                self.t("installer.ui.action_toggle"),
            ),
        ]

    def render_main_screen(self):
        th = self.theme
        cols = self.term.cols
        rows = self.term.rows
        if cols < MIN_COLS or rows < MIN_ROWS:
            return self.too_small_canvas(MIN_COLS, MIN_ROWS)
        block_w = min(cols - 2, max(MIN_COLS - 2, min(cols - 4, 100)))
        cfg_in = block_w - 2

        config_rows = self.main_config_rows()
        room = cfg_in - 3
        # Actions first, then values; labels take whatever is left, and are
        # only cut when the terminal is too narrow for all three.
        action_w = fit_column(max(display_width(r[2]) for r in config_rows) + 1, 8, room // 4)
        meta_need = max(display_width(r[1]) for r in config_rows) + 1
        label_w = fit_column(max(display_width(r[0]) for r in config_rows) + 2, 16, room - action_w - meta_need)
        meta_w = max(10, room - label_w - action_w)
        cfg_lines = []
        for idx, (label, meta, act) in enumerate(config_rows):
            focused = self.main_focus_section == "config" and self.main_config_idx == idx
            l_s = th.style(pad_right(truncate_plain(label, label_w - 1), label_w), bold=focused)
            m_s = pad_right(truncate_styled(meta, meta_w - 1), meta_w)
            a_s = th.style(truncate_plain(act, action_w).rjust(action_w), fg=th.c_accent if focused else th.c_dim, bold=focused)
            cfg_lines.append(self.selection_row(focused, l_s + m_s + a_s, cfg_in))

        cfg_bc = th.c_accent if self.main_focus_section == "config" else th.c_rule
        preview_badge = th.style(f"◆ {self.t('installer.ui.preview_badge')}", fg=th.c_warn) if self.state.preview else None
        cfg_box = self.frame_box(
            cfg_lines,
            block_w,
            border_color=cfg_bc,
            title=th.gradient(self.t("installer.ui.section_config"), bold=True),
            right_badge=preview_badge,
        )

        actions = self.main_actions()
        btn_parts = []
        for idx, (_aid, alabel, variant) in enumerate(actions):
            focused = self.main_focus_section == "actions" and self.main_action_idx == idx
            btn_parts.append(self.render_button(alabel, variant, focused, prefix="▶ " if variant == "primary" else ""))
        buttons_line = center_styled("  ".join(btn_parts), block_w)

        toast_txt, toast_kind = self.active_toast()
        if toast_txt:
            tc = th.c_danger if toast_kind == "error" else (th.c_warn if toast_kind == "warn" else th.c_accent)
            prefix = "✕ " if toast_kind == "error" else ("▲ " if toast_kind == "warn" else "◆ ")
            toast_line = center_styled(th.style(prefix + truncate_plain(toast_txt, block_w - 6), fg=tc, bold=True), block_w)
        else:
            toast_line = ""

        sys_line = center_styled(
            th.style(truncate_plain(
                f"{self.state.user_name}  ·  {self.state.cpu_info}  ·  {self.state.gpu_info}", block_w - 2
            ), fg=th.c_muted),
            block_w,
        )
        gh_url = f"https://github.com/{self.state.repo_slug}"
        links_line = center_styled(
            th.link(gh_url, f"github.com/{self.state.repo_slug}", fg=th.c_muted),
            block_w,
        )

        hints = [
            ("↑↓", self.t("installer.ui.hint_navigate")),
            ("←→", self.t("installer.ui.hint_switch")),
            ("Enter", self.t("installer.ui.hint_select")),
        ]
        if self.state.preview:
            hints.append(("s", self.t("installer.ui.preview_state_hint")))
        hints.append(("q", self.t("installer.ui.hint_quit")))
        footer = self.render_key_hints(hints, cols - 2)

        fixed = len(cfg_box) + 3
        show_sys = rows - fixed >= 12
        show_links = rows - fixed >= 16
        extra = (1 if show_sys else 0) + (1 if show_links else 0)
        header_budget = min(9, rows - fixed - extra - 1)
        meta = [th.style(self.t("installer.ui.tagline"), fg=th.c_muted), self.version_line(), self.distro_line()]
        header_lines, graphic_spec, graphic_pos = self.build_header_lockup(block_w, header_budget, meta)

        body = list(header_lines)
        spare = rows - (len(header_lines) + fixed + extra)
        if spare > 0:
            body.append("")
            spare -= 1
        if show_sys:
            body.append(sys_line)
        if spare > 1:
            body.append("")
            spare -= 1
        body.extend(cfg_box)
        if show_links:
            body.append(links_line)
        body.append(toast_line)
        body.append(buttons_line)
        return self.render_centered_block(body, block_w, footer, graphic_spec=graphic_spec, graphic_pos=graphic_pos)

    # ------------------------------------------------------------------
    # Modal screens
    # ------------------------------------------------------------------

    def modal_width(self, preferred):
        return max(40, min(preferred, self.term.cols - 4))

    def modal_title(self, text, color=None):
        th = self.theme
        if color is not None:
            return th.style(text, fg=color, bold=True)
        return th.gradient(text, bold=True)

    def render_packages_screen(self):
        th = self.theme
        rows = self.term.rows
        if self.term.cols < MIN_COLS or rows < MIN_ROWS:
            return self.too_small_canvas(MIN_COLS, MIN_ROWS)
        frame_w = self.modal_width(84)
        inner_w = frame_w - 2

        all_pkgs = self.state.active_packages()
        installed_total = sum(1 for p in all_pkgs if self.state.package_installed.get(p, False))
        missing_total = len(all_pkgs) - installed_total
        optional_tab = self.pkg_tab == PKG_TAB_OPTIONAL
        if optional_tab:
            opt_rows = self.optional_rows()
            pkg_row_idx = [i for i, r in enumerate(opt_rows) if r["kind"] == "pkg"]
            item_count = len(pkg_row_idx)
        else:
            filtered = self.filtered_packages()
            item_count = len(filtered)
        if self.pkg_cursor >= item_count:
            self.pkg_cursor = max(0, item_count - 1)

        list_h = max(4, min(16, rows - 10))
        # Scroll works on display rows; on the optional tab the cursor counts
        # packages only, so map it to its row (and keep its header visible).
        if optional_tab and pkg_row_idx:
            cursor_row = pkg_row_idx[self.pkg_cursor]
            top_row = cursor_row - 1 if cursor_row > 0 and opt_rows[cursor_row - 1]["kind"] == "header" else cursor_row
        else:
            cursor_row = top_row = self.pkg_cursor
        if top_row < self.pkg_scroll:
            self.pkg_scroll = top_row
        elif cursor_row >= self.pkg_scroll + list_h:
            self.pkg_scroll = cursor_row - list_h + 1

        lines = []
        summary = self.t("installer.ui.pkg_summary", total=len(all_pkgs), installed=installed_total, missing=missing_total)
        lines.append("  " + th.style(truncate_plain(summary, inner_w - 4), fg=th.c_muted))

        tabs = [
            f"{self.t('installer.ui.pkg_tab_all')} {len(all_pkgs)}",
            f"{self.t('installer.ui.pkg_tab_missing')} {missing_total}",
            f"{self.t('installer.ui.pkg_tab_installed')} {installed_total}",
        ]
        if self.state.optional_catalog:
            tabs.append(f"{self.tr('installer.ui.pkg_tab_optional', 'Optional')} {len(self.state.optional_selected)}")
        tab_parts = []
        for idx, lbl in enumerate(tabs):
            if idx == self.pkg_tab:
                tab_parts.append(th.style(f" {lbl} ", fg=th.c_dark_fg, bg=th.c_accent, bold=True) if th.depth else f"[{lbl}]")
            else:
                tab_parts.append(th.style(f" {lbl} ", fg=th.c_muted))
        lines.append("  " + " ".join(tab_parts))

        if self.pkg_searching or self.pkg_query:
            cursor_sym = th.style("▏", fg=th.c_accent, bold=True) if self.pkg_searching else ""
            search_line = th.style("  ⌕ ", fg=th.c_accent, bold=True) + self.pkg_query + cursor_sym
        else:
            search_line = th.style("  ⌕ " + self.t("installer.ui.pkg_search_placeholder"), fg=th.c_dim)
        lines.append(search_line)
        lines.append("__SEP__")

        total_items = len(opt_rows) if optional_tab else len(filtered)
        if optional_tab:
            hint = self.tr("installer.ui.optional_hint", "Extra apps, not needed by Flux. Space to select.")
            lines.insert(len(lines) - 1, "  " + th.style(truncate_plain(hint, inner_w - 4), fg=th.c_dim))
            list_h = max(3, list_h - 1)
            if self.pkg_scroll > max(0, total_items - list_h):
                self.pkg_scroll = max(0, total_items - list_h)
            if optional_tab and pkg_row_idx and cursor_row >= self.pkg_scroll + list_h:
                self.pkg_scroll = cursor_row - list_h + 1
        if total_items == 0:
            for i in range(list_h):
                if i == list_h // 2:
                    lines.append(center_styled(th.style(self.t("installer.ui.pkg_search_empty"), fg=th.c_dim), inner_w))
                else:
                    lines.append("")
        else:
            scrollable = total_items > list_h
            thumb_h = max(1, int(list_h * (list_h / max(list_h, total_items))))
            max_scroll = max(1, total_items - list_h)
            thumb_top = int((self.pkg_scroll / max_scroll) * max(0, list_h - thumb_h)) if scrollable else 0
            badge_w = min(18, max(10, inner_w // 5))
            name_w = max(10, inner_w - badge_w - 9)
            for row_i in range(list_h):
                item_i = self.pkg_scroll + row_i
                if scrollable:
                    sb_char = th.style("┃", fg=th.c_accent) if thumb_top <= row_i < thumb_top + thumb_h else th.style("│", fg=th.c_rule)
                else:
                    sb_char = " "
                if item_i < total_items and optional_tab:
                    lines.append(self.optional_row_line(opt_rows[item_i], item_i == cursor_row, inner_w, badge_w) + " " + sb_char + " ")
                elif item_i < total_items:
                    pkg, is_inst = filtered[item_i]
                    focused = item_i == self.pkg_cursor
                    icon = th.style("●", fg=th.c_success) if is_inst else th.style("↓", fg=th.c_warn, bold=True)
                    badge_txt = self.t("installer.ui.pkg_badge_installed") if is_inst else self.t("installer.ui.pkg_badge_missing")
                    badge = th.style(truncate_plain(badge_txt, badge_w).rjust(badge_w), fg=th.c_dim if is_inst else th.c_warn)
                    name = th.style(pad_right(truncate_plain(pkg, name_w), name_w), bold=focused)
                    body = icon + " " + name + badge
                    lines.append(self.selection_row(focused, body, inner_w - 3) + " " + sb_char + " ")
                else:
                    lines.append(" " * (inner_w - 2) + sb_char + " ")

        box = self.frame_box(lines, frame_w, border_color=th.c_accent, title=self.modal_title(self.t("installer.ui.pkg_title")))
        hints = [
            ("↑↓", self.t("installer.ui.hint_scroll")),
            ("←→", self.t("installer.ui.hint_filter")),
        ]
        if optional_tab:
            hints.append(("Space", self.t("installer.ui.action_toggle")))
        hints += [
            ("/", self.t("installer.ui.hint_search")),
            ("Esc", self.t("installer.ui.hint_back")),
        ]
        return self.render_centered(box, self.render_key_hints(hints))

    def optional_row_line(self, row, focused, inner_w, badge_w):
        th = self.theme
        width = inner_w - 3
        if row["kind"] == "header":
            return pad_right("  " + th.style(truncate_plain(row["label"], width - 2).upper(), fg=th.c_accent, bold=True), width)
        if row["installed"]:
            chk = th.style("●", fg=th.c_success)
            badge_txt, badge_fg = self.t("installer.ui.pkg_badge_installed"), th.c_dim
        elif row["selected"]:
            chk = th.style("◉", fg=th.c_accent, bold=True)
            badge_txt, badge_fg = ("AUR" if row["aur"] else ""), th.c_violet
        else:
            chk = th.style("○", fg=th.c_dim)
            badge_txt, badge_fg = ("AUR" if row["aur"] else ""), th.c_dim
        badge = th.style(truncate_plain(badge_txt, badge_w).rjust(badge_w), fg=badge_fg)
        name_w = max(10, width - badge_w - 6)
        label_w = min(display_width(row["label"]), max(6, name_w // 2 + 4))
        label = truncate_plain(row["label"], label_w)
        rest = max(0, name_w - display_width(label) - 2)
        pkg = truncate_plain(row["name"], rest) if rest >= 4 and row["name"] != row["label"].lower() else ""
        name = th.style(label, bold=focused or row["selected"]) + ("  " + th.style(pkg, fg=th.c_dim) if pkg else "")
        return self.selection_row(focused, "  " + chk + " " + pad_right(name, name_w) + badge, width)

    def render_compositors_screen(self):
        th = self.theme
        if self.term.cols < MIN_COLS or self.term.rows < MIN_ROWS:
            return self.too_small_canvas(MIN_COLS, MIN_ROWS)
        frame_w = self.modal_width(68)
        inner_w = frame_w - 2

        lines = []
        sub = self.t("installer.ui.compositors_subtitle", count=len(self.state.selected_compositors))
        lines.append("  " + th.style(sub, fg=th.c_accent, bold=True) + th.style("  ·  " + self.t("installer.ui.compositors_hint"), fg=th.c_dim))
        lines.append("__SEP__")

        st_w = 16
        name_w = max(12, inner_w - st_w - 10)
        for idx, (cid, cname) in enumerate(COMPOSITORS):
            selected = cid in self.state.selected_compositors
            installed = bool(self.state.compositor_installed.get(cid, False))
            focused = self.comp_cursor == idx
            chk = th.style("◉", fg=th.c_accent, bold=True) if selected else th.style("○", fg=th.c_dim)
            st_txt = (self.t("installer.ui.installed") if installed else self.t("installer.ui.not_installed")).strip().strip("()")
            st = th.style(truncate_plain(st_txt, st_w).rjust(st_w), fg=th.c_success if installed else th.c_dim)
            name = th.style(pad_right(cname, name_w), bold=focused or selected)
            lines.append(self.selection_row(focused, f"{chk} {name}{st}", inner_w))

        lines.append("__SEP__")
        done_focused = self.comp_cursor == len(COMPOSITORS)
        lines.append(center_styled(self.render_button(self.t("installer.ui.done"), "primary", done_focused, prefix="✓ "), inner_w))

        box = self.frame_box(lines, frame_w, border_color=th.c_accent, title=self.modal_title(self.t("installer.ui.compositors_title").strip("= ")))
        hints = [
            ("↑↓", self.t("installer.ui.hint_navigate")),
            ("Space", self.t("installer.ui.action_toggle")),
            ("Esc", self.t("installer.ui.hint_back")),
        ]
        return self.render_centered(box, self.render_key_hints(hints))

    def render_sddm_screen(self):
        th = self.theme
        if self.term.cols < MIN_COLS or self.term.rows < MIN_ROWS:
            return self.too_small_canvas(MIN_COLS, MIN_ROWS)
        frame_w = self.modal_width(78)
        inner_w = frame_w - 2

        lines = []
        if self.state.current_dm:
            dm_msg = self.t("installer.ui.sddm_detected_active", dm=self.state.current_dm)
            lines.append("  " + th.style("▲ " + truncate_plain(dm_msg, inner_w - 6), fg=th.c_warn))
        else:
            lines.append("  " + th.style(truncate_plain(self.t("installer.ui.sddm_detected_none"), inner_w - 4), fg=th.c_muted))
        lines.append("  " + th.style(truncate_plain(self.t("installer.ui.sddm_hint"), inner_w - 4), fg=th.c_dim))
        lines.append("__SEP__")

        rows = self.sddm_rows()
        if self.sddm_cursor >= len(rows):
            self.sddm_cursor = len(rows) - 1

        toggle_w = min(28, max(18, inner_w // 3))
        label_w = max(16, inner_w - toggle_w - 4)
        for idx, row_id in enumerate(rows):
            if row_id == "done":
                continue
            focused = self.sddm_cursor == idx
            if row_id == "install":
                lbl = self.t("installer.ui.sddm_opt_install")
                tog = self.render_pill_toggle(self.state.opt_sddm, self.t("installer.ui.status_enabled"), self.t("installer.ui.status_disabled"), focused)
            elif row_id == "replace":
                lbl = self.t("installer.ui.sddm_opt_disable", dm=self.state.current_dm)
                tog = self.render_pill_toggle(self.state.replace_dm, self.t("installer.ui.status_yes"), self.t("installer.ui.status_no"), focused)
            else:
                lbl = self.t("installer.ui.sddm_opt_wayland")
                tog = self.render_pill_toggle(self.state.sddm_wayland, self.t("installer.ui.status_wayland"), self.t("installer.ui.status_x11"), focused)
            body = th.style(pad_right(truncate_plain(lbl, label_w - 1), label_w), bold=focused) + pad_right(tog, toggle_w)
            lines.append(self.selection_row(focused, body, inner_w))

        lines.append("__SEP__")
        done_focused = rows[self.sddm_cursor] == "done"
        lines.append(center_styled(self.render_button(self.t("installer.ui.done"), "primary", done_focused, prefix="✓ "), inner_w))

        box = self.frame_box(lines, frame_w, border_color=th.c_accent, title=self.modal_title(self.t("installer.ui.sddm_title").strip("= ")))
        hints = [
            ("↑↓", self.t("installer.ui.hint_navigate")),
            ("←→", self.t("installer.ui.action_toggle")),
            ("Esc", self.t("installer.ui.hint_back")),
        ]
        return self.render_centered(box, self.render_key_hints(hints))

    def render_uninstall_confirm_screen(self):
        th = self.theme
        if self.term.cols < MIN_COLS or self.term.rows < MIN_ROWS:
            return self.too_small_canvas(MIN_COLS, MIN_ROWS)
        frame_w = self.modal_width(74)
        inner_w = frame_w - 2

        lines = [""]
        lines.append("  " + th.style("✕  " + truncate_plain(self.t("installer.ui.uninstall_title"), inner_w - 7), fg=th.c_danger, bold=True))
        lines.append("")
        for ln in wrap_plain(self.t("installer.ui.uninstall_removes"), inner_w - 6):
            lines.append("   " + ln)
        lines.append("")
        for ln in wrap_plain(self.t("installer.ui.uninstall_keeps"), inner_w - 6):
            lines.append("   " + th.style(ln, fg=th.c_muted))
        lines.append("")
        lines.append("__SEP__")
        b_cancel = self.render_button(self.t("installer.ui.uninstall_cancel"), "subtle", self.uninstall_cursor == 0)
        b_confirm = self.render_button(self.t("installer.ui.uninstall_confirm"), "danger", self.uninstall_cursor == 1, prefix="✕ ")
        lines.append(center_styled(b_cancel + "   " + b_confirm, inner_w))

        box = self.frame_box(lines, frame_w, border_color=th.c_danger, title=self.modal_title(self.t("installer.ui.menu_uninstall"), th.c_danger))
        hints = [
            ("←→", self.t("installer.ui.hint_switch")),
            ("Enter", self.t("installer.ui.hint_select")),
            ("Esc", self.t("installer.ui.hint_back")),
        ]
        return self.render_centered(box, self.render_key_hints(hints))

    def render_auth_screen(self):
        th = self.theme
        if self.term.cols < MIN_COLS or self.term.rows < MIN_ROWS:
            return self.too_small_canvas(MIN_COLS, MIN_ROWS)
        frame_w = self.modal_width(64)
        inner_w = frame_w - 2

        lines = [""]
        lines.append(center_styled(truncate_plain(self.t("installer.auth.prompt"), inner_w - 4), inner_w))
        lines.append("")
        field_w = min(36, inner_w - 10)
        masked = "•" * len(self.auth_password)
        shown = masked[-(field_w - 2):] if len(masked) > field_w - 2 else masked
        cursor_ch = th.style("▏", fg=th.c_accent, bold=True) if not self.auth_busy else ""
        field = th.style("› ", fg=th.c_accent, bold=True) + pad_right(th.style(shown, bold=True) + cursor_ch, field_w)
        lines.append(center_styled(field, inner_w))
        lines.append(center_styled(th.style("─" * (field_w + 2), fg=th.c_accent if not self.auth_error else th.c_danger), inner_w))
        if self.auth_busy:
            sp = SPINNER_FRAMES[self.spinner_idx % len(SPINNER_FRAMES)]
            lines.append(center_styled(th.style(f"{sp} {self.t('installer.auth.verifying')}", fg=th.c_accent), inner_w))
        elif self.auth_error:
            lines.append(center_styled(th.style("✕ " + self.auth_error, fg=th.c_danger, bold=True), inner_w))
        else:
            lines.append(center_styled(th.style(truncate_plain(self.t("installer.auth.hint"), inner_w - 4), fg=th.c_dim), inner_w))
        lines.append("")

        box = self.frame_box(lines, frame_w, border_color=th.c_violet, title=self.modal_title(self.t("installer.auth.title")))
        hints = [
            ("Enter", self.t("installer.ui.hint_select")),
            ("Esc", self.t("installer.ui.hint_back")),
        ]
        return self.render_centered(box, self.render_key_hints(hints))

    # ------------------------------------------------------------------
    # Progress screen
    # ------------------------------------------------------------------

    def target_progress(self):
        if not self.steps:
            return 0.0
        total_w = sum(s.weight for s in self.steps)
        if total_w <= 0:
            return 0.0
        acc = 0.0
        for s in self.steps:
            if s.status in ("done", "skipped"):
                acc += s.weight
            elif s.status == "running":
                sub = s.sub_ratio if s.sub_ratio >= 0 else 0.35
                acc += s.weight * max(0.05, min(0.95, sub))
        return max(0.0, min(1.0, acc / total_w))

    def step_glyph(self, st):
        th = self.theme
        if st.status == "done":
            return th.style("●", fg=th.c_success)
        if st.status == "running":
            return th.style(SPINNER_FRAMES[self.spinner_idx % len(SPINNER_FRAMES)], fg=th.c_accent, bold=True)
        if st.status == "failed":
            return th.style("✕", fg=th.c_danger, bold=True)
        if st.status == "skipped":
            return th.style("–", fg=th.c_dim)
        return th.style("○", fg=th.c_dim)

    def progress_counts(self):
        done = sum(1 for s in self.steps if s.status == "done")
        skipped = sum(1 for s in self.steps if s.status == "skipped")
        failed = sum(1 for s in self.steps if s.status == "failed")
        return done, skipped, failed

    def current_step_number(self):
        return min(len(self.steps), self.active_step_idx + 1) if self.steps else 0

    def log_line_style(self, raw):
        th = self.theme
        low = raw.lower()
        if "[ ok ]" in low or "successfully" in low:
            return th.style(raw, fg=th.c_success)
        if "[ failed ]" in low or "[ error ]" in low or low.startswith("error"):
            return th.style(raw, fg=th.c_danger)
        if "[ warn ]" in low or low.startswith("warning"):
            return th.style(raw, fg=th.c_warn)
        if low.startswith("::") or low.startswith("->") or "[ info ]" in low:
            return th.style(raw, fg=th.c_accent)
        return th.style(raw, fg=th.c_muted)

    def render_rail(self, width, height):
        th = self.theme
        lines = []
        done, skipped, _failed = self.progress_counts()
        title = th.style(truncate_plain(self.t("installer.ui.progress_steps_title"), width - 8), fg=th.c_muted, bold=True)
        count = th.style(f"{done + skipped}/{len(self.steps)}", fg=th.c_dim)
        lines.append(self.split_line(title, count, width))
        lines.append(th.style("─" * width, fg=th.c_rule))
        avail = max(1, height - len(lines))
        n = len(self.steps)
        start = 0
        if n > avail:
            start = max(0, min(self.active_step_idx - avail // 2, n - avail))
        for idx in range(start, min(n, start + avail)):
            st = self.steps[idx]
            if (idx == start and start > 0) or (idx == start + avail - 1 and idx < n - 1):
                lines.append(th.style("  ⋮", fg=th.c_dim))
                continue
            glyph = self.step_glyph(st)
            if st.status in ("done", "running", "failed") and st.duration > 0:
                dur_txt = format_duration(st.duration).strip()
            else:
                dur_txt = ""
            dur_col = {"running": th.c_accent, "failed": th.c_danger}.get(st.status, th.c_dim)
            dur = th.style(dur_txt, fg=dur_col)
            label_w = max(4, width - 3 - display_width(dur_txt) - 1)
            label_txt = truncate_plain(st.label, label_w)
            if st.status == "running":
                label = th.style(label_txt, bold=True)
            elif st.status == "failed":
                label = th.style(label_txt, fg=th.c_danger, bold=True)
            elif st.status == "done":
                label = label_txt
            else:
                label = th.style(label_txt, fg=th.c_dim)
            lines.append(self.split_line(f"{glyph}  {label}", dur, width) if dur_txt else f"{glyph}  {label}")
        while len(lines) < height:
            lines.append("")
        return lines[:height]

    def progress_bars(self, width):
        th = self.theme
        active = self.steps[self.active_step_idx] if self.active_step_idx < len(self.steps) else None
        pct = int(round(self.display_progress * 100))
        o_label = self.tr("installer.ui.progress_overall", "Overall")
        s_label = self.tr("installer.ui.progress_current", "Current step")
        label_w = min(16, max(display_width(o_label), display_width(s_label)) + 2)
        show_labels = width >= 52
        lw = label_w if show_labels else 0
        bar_w = max(8, width - lw - 6)

        if self.step_failed:
            o_stops = (th.c_danger, th.c_warn)
        else:
            o_stops = th.brand
        o_bar = th.progress_bar(self.display_progress, bar_w, stops=o_stops)
        o_pct = th.style(f"{pct:>4d}%", fg=th.c_danger if self.step_failed else th.c_accent, bold=True)

        if active is not None and active.status == "running" and active.sub_ratio < 0:
            s_bar = th.comet_bar(bar_w, self.spinner_idx)
            s_pct = th.style("   ··", fg=th.c_dim)
        else:
            ratio = 0.0
            if active is not None:
                if active.status in ("done", "skipped"):
                    ratio = 1.0
                elif active.sub_ratio >= 0:
                    ratio = active.sub_ratio
            stops = (th.c_danger, th.c_warn) if (active is not None and active.status == "failed") else (th.c_accent, th.c_accent)
            s_bar = th.progress_bar(ratio, bar_w, stops=stops, fill="─", track="─")
            s_pct = th.style(f"{int(round(ratio * 100)):>4d}%", fg=th.c_muted)

        o_lbl = th.style(pad_right(truncate_plain(o_label, label_w - 1), label_w), fg=th.c_muted) if show_labels else ""
        s_lbl = th.style(pad_right(truncate_plain(s_label, label_w - 1), label_w), fg=th.c_muted) if show_labels else ""
        return [f"{o_lbl}{o_bar} {o_pct}", f"{s_lbl}{s_bar} {s_pct}"]

    def log_view(self, width, height, expanded):
        th = self.theme
        all_logs = list(self.log_lines)
        if expanded:
            max_off = max(0, len(all_logs) - height)
            self.log_scroll = max(0, min(self.log_scroll, max_off))
            end_i = len(all_logs) - self.log_scroll
            visible = all_logs[max(0, end_i - height):end_i]
        else:
            visible = all_logs[-height:] if height > 0 else []
        out = [self.log_line_style(truncate_plain(ln, width)) for ln in visible]
        while len(out) < height:
            out.append("")
        return out[:height]

    def bottom_controls(self, width):
        th = self.theme
        out = []
        if self.waiting_input:
            out.append(th.style("▲ " + truncate_plain(self.t("installer.ui.progress_waiting_input"), width - 2), fg=th.c_warn, bold=True))
            shown = ("•" * len(self.input_buffer)) if self.input_masked else self.input_buffer
            out.append(th.style("› ", fg=th.c_accent, bold=True) + truncate_plain(shown, width - 4) + th.style("▏", fg=th.c_accent))
        if self.step_failed:
            btns = [
                self.render_button(self.t("installer.ui.progress_retry"), "primary", self.fail_btn_idx == 0),
                self.render_button(self.t("installer.ui.progress_continue"), "warn", self.fail_btn_idx == 1),
                self.render_button(self.t("installer.ui.progress_abort"), "danger", self.fail_btn_idx == 2),
            ]
            title = th.style("✕ " + self.t("installer.ui.progress_failed_title"), fg=th.c_danger, bold=True)
            out.append(truncate_styled(title + "   " + " ".join(btns), width))
        return out

    def main_pane(self, width, height, compact):
        th = self.theme
        active = self.steps[self.active_step_idx] if self.active_step_idx < len(self.steps) else None
        cur_num = self.current_step_number()
        total = len(self.steps)
        lines = []

        if self.log_expanded:
            status = self.step_glyph(active) + " " if active else ""
            status += th.style(f"{cur_num}/{total}", fg=th.c_muted) + "  " + (active.label if active else "")
            pct = th.style(f"{int(round(self.display_progress * 100))}%", fg=th.c_accent, bold=True)
            lines.append(self.split_line(status, pct, width))
        elif compact:
            head = (self.step_glyph(active) + " " if active else "") + th.style(
                self.t("installer.ui.progress_step_of", current=cur_num, total=total), fg=th.c_muted
            )
            head += th.style(" · ", fg=th.c_dim) + th.style(active.label if active else "", bold=True)
            dur = th.style(format_duration(active.duration).strip(), fg=th.c_accent) if active and active.duration > 0 else ""
            lines.append(self.split_line(head, dur, width))
            dots = " ".join(self.step_glyph(s) for s in self.steps)
            sub = th.style(truncate_plain(active.sub_text, max(4, width - 2 * total - 4)), fg=th.c_muted) if active and active.sub_text else ""
            if 2 * total + 2 > width:
                dots = ""
            lines.append(self.split_line(dots, sub, width) if dots else sub)
            lines.extend(self.progress_bars(width))
        else:
            title = th.style(truncate_plain(active.label if active else "", width - 10), bold=True)
            dur = th.style(format_duration(active.duration).strip(), fg=th.c_accent) if active and active.duration > 0 else ""
            lines.append(self.split_line(title, dur, width))
            meta = self.t("installer.ui.progress_step_of", current=cur_num, total=total)
            if active and active.sub_text:
                meta += f"  ·  {active.sub_text}"
            lines.append(th.style(truncate_plain(meta, width), fg=th.c_muted))
            lines.append("")
            lines.extend(self.progress_bars(width))
            lines.append("")

        controls = self.bottom_controls(width)
        scroll_hint = th.style(f"↑{self.log_scroll}", fg=th.c_warn) if self.log_expanded and self.log_scroll else None
        log_title = th.style(self.t("installer.ui.progress_output_title"), fg=th.c_muted, bold=True)
        right = scroll_hint or th.style("l " + self.t("installer.ui.hint_toggle_log"), fg=th.c_dim)
        lines.append(self.rule_line(width, log_title, right))
        log_h = max(1, height - len(lines) - len(controls))
        lines.extend(self.log_view(width, log_h, self.log_expanded))
        lines.extend(controls)
        while len(lines) < height:
            lines.append("")
        return lines[:height]

    def render_progress_screen(self):
        th = self.theme
        cols = self.term.cols
        rows = self.term.rows
        if cols < MIN_COLS or rows < MIN_ROWS:
            return self.too_small_canvas(MIN_COLS, MIN_ROWS)
        self._pending_graphic = None

        target_p = self.target_progress()
        self.display_progress += (target_p - self.display_progress) * 0.25
        if abs(target_p - self.display_progress) < 0.004:
            self.display_progress = target_p

        width = min(cols - 2, 140)
        margin = " " * max(0, (cols - width) // 2)
        mode_title_key = {
            "install": "installer.ui.progress_installing",
            "update": "installer.ui.progress_updating",
            "reinstall": "installer.ui.progress_reinstalling",
            "uninstall": "installer.ui.progress_uninstalling",
        }.get(self.run_mode, "installer.ui.progress_installing")
        elapsed = time.monotonic() - self.run_started_at if self.run_started_at else 0.0
        ver_label = (
            f"v{self.state.old_version} → v{self.state.target_version}"
            if self.run_mode == "update" and self.state.old_version
            else f"v{self.state.target_version}"
        )
        right0 = th.style(ver_label, fg=th.c_accent) + th.style(f"  {format_mmss(elapsed)}", fg=th.c_muted)
        title = th.gradient(self.t(mode_title_key), bold=True)
        sub = self.distro_line()
        if self.state.selected_compositors and self.run_mode != "uninstall":
            sub += th.style("  ·  " + self.compositor_names(), fg=th.c_muted)
        pct = int(round(self.display_progress * 100))
        right1 = th.style(f"{pct}%", fg=th.c_danger if self.step_failed else th.c_accent, bold=True)

        header = []
        wm = WORDMARK_S
        if width >= len(wm[0]) + 3 + 44:
            pad = " " * 3
            header.append(self.split_line(th.gradient(wm[0], bold=True) + pad + title, right0, width))
            header.append(self.split_line(th.gradient(wm[1], bold=True) + pad + sub, right1, width))
        else:
            header.append(self.split_line(title, right0, width))
            header.append(self.split_line(sub, right1, width))
        header.append(th.style("─" * width, fg=th.c_rule))

        hints = [("l", self.t("installer.ui.hint_toggle_log"))]
        if self.step_failed:
            hints = [("←→", self.t("installer.ui.hint_switch")), ("Enter", self.t("installer.ui.hint_select"))] + hints
        if self.log_expanded or self.step_failed:
            hints.append(("↑↓", self.t("installer.ui.hint_scroll")))
        if self.state.preview and not self.step_failed:
            hints.append(("f", self.t("installer.ui.hint_fast_forward")))
        if self.state.preview:
            status = th.style(f"◆ {self.t('installer.ui.preview_badge')}", fg=th.c_warn)
        elif self.install_log_file:
            status = th.style(truncate_plain(self.install_log_file, max(10, width // 3)), fg=th.c_dim)
        else:
            status = ""
        hint_s = self.render_key_hints(hints, max(10, width - display_width(status) - 2))
        footer = [th.style("─" * width, fg=th.c_rule), self.split_line(hint_s, status, width) if status else hint_s]

        body_h = rows - len(header) - len(footer)
        full = width >= 92 and rows >= 22 and not self.log_expanded
        if full:
            # Room for the longest step and its timer, but never squeezing
            # the progress pane below 60 columns.
            rail_need = max((display_width(st.label) for st in self.steps), default=0) + 11
            rail_w = fit_column(rail_need, 30, min(width * 2 // 5, width - 63))
            main_w = width - rail_w - 3
            rail = self.render_rail(rail_w, body_h)
            pane = self.main_pane(main_w, body_h, compact=False)
            sep = th.style("│", fg=th.c_rule)
            body = [pad_right(rail[i], rail_w) + " " + sep + " " + pane[i] for i in range(body_h)]
        else:
            body = self.main_pane(width, body_h, compact=True)

        canvas = [margin + ln for ln in header + body + footer]
        return canvas[:rows]

    # ------------------------------------------------------------------
    # Summary screen
    # ------------------------------------------------------------------

    def complete_buttons(self):
        if self.run_mode == "uninstall":
            btns = [("exit", self.t("installer.ui.btn_exit"), "primary")]
        else:
            btns = [
                ("exit", self.t("installer.ui.btn_exit"), "primary"),
                ("reboot", self.t("installer.ui.btn_restart"), "accent"),
            ]
        if self.state.preview:
            btns.append(("menu", self.t("installer.ui.btn_return_menu"), "subtle"))
        return btns

    def highlight_commands(self, text):
        th = self.theme
        out = []
        last = 0
        for m in COMMAND_RE.finditer(text):
            out.append(text[last:m.start()])
            out.append(th.style(m.group(0), fg=th.c_accent, bold=True))
            last = m.end()
        out.append(text[last:])
        return "".join(out)

    def next_step_lines(self, width):
        th = self.theme
        bullet = th.style("›", fg=th.c_violet, bold=True) + " "
        items = []
        if kernel_update_pending():
            items.append(self.tr("installer.ui.next_reboot_kernel", "The kernel was updated. Restart the computer so Bluetooth keyboards and mice work."))
        items.append(self.t("installer.ui.restart_prompt"))
        comps = self.compositor_names()
        if comps:
            items.append(self.tr("installer.ui.next_login", "Log out and choose {compositor} on the login screen.", compositor=comps))
        items.append(self.tr("installer.ui.next_cli", "Control the shell from a terminal with fluxsh --help."))
        items.append(self.t("installer.ui.self_update_hint"))
        out = []
        for item in items:
            wrapped = wrap_plain(item, width - 4)
            out.append([" " + (bullet if i == 0 else "  ") + self.highlight_commands(ln) for i, ln in enumerate(wrapped)])
        return out

    def summary_card(self, inner_w, compact):
        th = self.theme
        if self.run_mode == "uninstall":
            return ["  " + ln for ln in wrap_plain(self.t("installer.uninstall.done"), inner_w - 4)]
        success_msg = self.t("installer.ui.installed_success", ver=self.state.target_version, commit=self.state.target_commit)
        card = ["  " + th.style(truncate_plain(success_msg, inner_w - 4), fg=th.c_success, bold=True)]
        if not compact:
            card.append("")
        sddm_s = (
            f"{self.t('installer.ui.status_enabled')} · {self.t('installer.ui.status_wayland') if self.state.sddm_wayland else self.t('installer.ui.status_x11')}"
            if self.state.opt_sddm
            else self.t("installer.ui.status_disabled")
        )
        wp_s = self.t("installer.ui.status_full_pack") if self.state.install_full_wallpapers else self.t("installer.ui.status_random_pack")
        summary_rows = []
        if not compact:
            summary_rows.append((self.t("installer.ui.complete_version"), th.style(f"v{self.state.target_version}", fg=th.c_accent, bold=True) + th.style(f"  {self.state.target_commit}", fg=th.c_dim)))
        summary_rows += [
            (self.t("installer.ui.complete_compositors"), self.compositor_names() or "–"),
            (self.t("installer.ui.complete_sddm"), sddm_s),
            (self.t("installer.ui.complete_wallpapers"), wp_s),
            (self.t("installer.ui.complete_duration"), format_duration(self.run_total_duration).strip()),
        ]
        if self.steps and not compact:
            done, skipped, failed = self.progress_counts()
            steps_s = (
                th.style(f"● {done}", fg=th.c_success)
                + th.style(f"   – {skipped}", fg=th.c_dim)
                + th.style(f"   ✕ {failed}", fg=th.c_danger if failed else th.c_dim)
            )
            summary_rows.append((self.t("installer.ui.progress_steps_title"), steps_s))
        key_w = fit_column(max(display_width(k) for k, _ in summary_rows) + 3, 12, inner_w // 2)
        for k, v in summary_rows:
            card.append("  " + th.style(pad_right(truncate_plain(k, key_w - 2), key_w), fg=th.c_muted) + truncate_styled(v, inner_w - key_w - 3))
        if self.state.failed_pkgs:
            card.append("__SEP__")
            card.append("  " + th.style("▲ " + truncate_plain(self.t("installer.ui.failed_packages"), inner_w - 6), fg=th.c_warn, bold=True))
            for ln in wrap_plain(", ".join(self.state.failed_pkgs), inner_w - 6):
                card.append("    " + th.style(ln, fg=th.c_danger))
            if self.state.log_path and not compact:
                card.append("    " + th.style(truncate_plain(self.t("installer.ui.progress_log_saved", path=self.state.log_path), inner_w - 6), fg=th.c_dim))
        return card

    def render_complete_screen(self):
        th = self.theme
        cols = self.term.cols
        rows = self.term.rows
        if cols < MIN_COLS or rows < MIN_ROWS:
            return self.too_small_canvas(MIN_COLS, MIN_ROWS)
        block_w = min(cols - 2, max(MIN_COLS - 2, min(cols - 4, 96)))
        inner_w = block_w - 2

        title_key = {
            "install": "installer.ui.complete_title_install",
            "update": "installer.ui.complete_title_update",
            "reinstall": "installer.ui.complete_title_reinstall",
            "uninstall": "installer.ui.complete_title_uninstall",
        }.get(self.run_mode, "installer.ui.complete_title_install")
        has_failures = bool(self.state.failed_pkgs) or any(s.status == "failed" for s in self.steps)
        glyph = th.style("▲ ", fg=th.c_warn, bold=True) if has_failures else th.style("✓ ", fg=th.c_success, bold=True)
        status_line = glyph + th.style(self.t(title_key), bold=True)
        preview_badge = th.style(f"◆ {self.t('installer.ui.preview_badge')}", fg=th.c_warn) if self.state.preview else None
        box_bc = th.c_warn if has_failures else th.c_success
        summary_title = th.gradient(self.t("installer.ui.complete_summary"), bold=True)

        toast_txt, toast_kind = self.active_toast()
        toast_line = ""
        if toast_txt:
            tc = th.c_warn if toast_kind == "warn" else th.c_accent
            toast_line = center_styled(th.style("◆ " + truncate_plain(toast_txt, block_w - 4), fg=tc, bold=True), block_w)

        btns = self.complete_buttons()
        if self.complete_btn_idx >= len(btns):
            self.complete_btn_idx = 0
        btn_str = center_styled(
            "  ".join(self.render_button(lbl, var, self.complete_btn_idx == idx) for idx, (_bid, lbl, var) in enumerate(btns)),
            block_w,
        )
        hints = [
            ("←→", self.t("installer.ui.hint_switch")),
            ("Enter", self.t("installer.ui.hint_select")),
            ("q", self.t("installer.ui.hint_quit")),
        ]
        footer = self.render_key_hints(hints, cols - 2)

        next_items = self.next_step_lines(inner_w) if self.run_mode != "uninstall" else []
        fixed = 3  # toast, buttons, footer
        min_header = 3

        # Progressively simplify until everything fits: full card, then a
        # compact card, then fewer next steps.
        full_card = self.summary_card(inner_w, False)
        compact_card = self.summary_card(inner_w, True)
        n_all = len(next_items)

        def next_height(n):
            return sum(len(item) for item in next_items[:n])

        plans = [
            (full_card, n_all, 4),
            (compact_card, n_all, 4),
            (compact_card, n_all, min_header),
        ]
        plans += [(compact_card, n, min_header) for n in range(n_all - 1, 1, -1)]
        plans.append((compact_card, 0, min_header))
        chosen = plans[-1]
        for plan in plans:
            card, n_next, header_need = plan
            height = len(card) + 2 + (next_height(n_next) + 2 if n_next else 0)
            if height + fixed + header_need <= rows:
                chosen = plan
                break
        card, n_next, _need = chosen

        sections = [self.frame_box(card, block_w, border_color=box_bc, title=summary_title, right_badge=preview_badge)]
        if n_next:
            sections.append(self.frame_box([ln for item in next_items[:n_next] for ln in item], block_w, border_color=th.c_rule,
                                           title=th.gradient(self.tr("installer.ui.next_steps", "Next steps"), bold=True)))
        sections_h = sum(len(s) for s in sections)

        header_budget = min(9, rows - fixed - sections_h - 1)
        header_lines, graphic_spec, graphic_pos = self.build_header_lockup(
            block_w, max(min_header, header_budget), [status_line, self.distro_line()]
        )
        body = list(header_lines)
        if rows - fixed - len(header_lines) - sections_h > 0:
            body.append("")
        for sec in sections:
            body.extend(sec)
        body.append(toast_line)
        body.append(btn_str)
        return self.render_centered_block(body, block_w, footer, graphic_spec=graphic_spec, graphic_pos=graphic_pos)

    def draw(self):
        self._pending_graphic = None
        if self.screen == "main":
            canvas = self.render_main_screen()
        elif self.screen == "packages":
            canvas = self.render_packages_screen()
        elif self.screen == "compositors":
            canvas = self.render_compositors_screen()
        elif self.screen == "sddm":
            canvas = self.render_sddm_screen()
        elif self.screen == "uninstall_confirm":
            canvas = self.render_uninstall_confirm_screen()
        elif self.screen == "auth":
            canvas = self.render_auth_screen()
        elif self.screen == "progress":
            canvas = self.render_progress_screen()
        else:
            canvas = self.render_complete_screen()
        cols = self.term.cols
        canvas = [ln if display_width(ln) <= cols else truncate_styled(ln, cols) for ln in canvas[: self.term.rows]]
        try:
            self.term.render_lines(canvas, graphic=self._pending_graphic)
        except TypeError:
            self.term.render_lines(canvas)

    def build_steps(self, mode):
        if mode == "uninstall":
            return [
                StepItem("uninstall_stop", self.t("installer.steps.uninstall_stop"), weight=1.0),
                StepItem("uninstall_reset", self.t("installer.steps.uninstall_reset"), weight=1.0),
                StepItem("uninstall_remove", self.t("installer.steps.uninstall_remove"), weight=2.0),
            ]
        steps = [StepItem("prepare", self.t("installer.steps.prepare"), weight=0.6)]
        if self.state.install_state == "legacy":
            steps.append(StepItem("migrate", self.t("installer.steps.migrate"), weight=1.0))
        elif self.state.install_state == "fresh" or self.state.is_reinstall:
            steps.append(StepItem("backup", self.t("installer.steps.backup"), weight=0.8))
        steps.extend([
            StepItem("deps", self.t("installer.steps.deps"), weight=4.5),
            StepItem("ski", self.t("installer.steps.ski"), weight=1.2),
            StepItem("audio", self.t("installer.steps.audio"), weight=1.2),
            StepItem("gamma", self.t("installer.steps.gamma"), weight=1.0),
            StepItem("core", self.t("installer.steps.core"), weight=1.0),
            StepItem("todo", self.t("installer.steps.todo"), weight=0.6),
        ])
        if self.state.agents_selected():
            steps.append(StepItem("agents", self.t("installer.steps.agents"), weight=0.8))
        steps.extend([
            StepItem("deploy", self.t("installer.steps.deploy"), weight=1.5),
            StepItem(
                "sddm",
                self.t("installer.steps.sddm"),
                status="pending" if self.state.opt_sddm else "skipped",
                weight=1.0,
            ),
            StepItem("wallpapers", self.t("installer.steps.wallpapers"), weight=2.0),
            StepItem("config", self.t("installer.steps.config"), weight=1.2),
            StepItem("finalize", self.t("installer.steps.finalize"), weight=0.6),
        ])
        return steps

    def begin_action(self, mode):
        if mode in ("install", "update", "reinstall"):
            if not self.state.selected_compositors:
                self.set_toast(self.t("installer.ui.error_no_compositor"), kind="error", duration=4.0)
                self.main_focus_section = "config"
                self.main_config_idx = 1
                return
            self.state.is_reinstall = mode == "reinstall"
            self.state.do_uninstall = False
        elif mode == "uninstall":
            self.state.do_uninstall = True

        self.auth_next_mode = mode
        if self.state.preview:
            if self.state.auth_demo:
                self.auth_password = ""
                self.auth_error = ""
                self.screen = "auth"
                return
            self.start_pipeline(mode)
            return

        check = subprocess.run(["sudo", "-n", "true"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        if check.returncode == 0:
            self._start_sudo_keepalive()
            self.start_pipeline(mode)
        else:
            self.auth_password = ""
            self.auth_error = ""
            self.screen = "auth"

    def _start_sudo_keepalive(self):
        self.sudo_keepalive_stop.clear()

        def worker():
            while not self.sudo_keepalive_stop.wait(45.0):
                subprocess.run(["sudo", "-n", "-v"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

        self.sudo_keepalive_thread = threading.Thread(target=worker, daemon=True)
        self.sudo_keepalive_thread.start()

    def _stop_sudo_keepalive(self):
        self.sudo_keepalive_stop.set()

    def _stop_prefetch(self):
        stage_dir = getattr(self, "stage_libexec_dir", "")
        if not stage_dir:
            return
        pids_file = os.path.join(stage_dir, "prefetch", "pids")
        if os.path.isfile(pids_file):
            try:
                with open(pids_file, "r", encoding="utf-8") as fh:
                    for raw in fh:
                        raw = raw.strip()
                        if not raw.isdigit():
                            continue
                        pid = int(raw)
                        try:
                            os.killpg(pid, signal.SIGTERM)
                        except OSError:
                            try:
                                os.kill(pid, signal.SIGTERM)
                            except OSError:
                                pass
            except OSError:
                pass
            try:
                os.remove(pids_file)
            except OSError:
                pass
        shutil.rmtree(os.path.join(stage_dir, "prefetch"), ignore_errors=True)

    def verify_sudo_password(self):
        if self.state.preview:
            self.auth_busy = True
            self.draw()
            time.sleep(0.35)
            self.auth_busy = False
            self.auth_password = ""
            self.start_pipeline(self.auth_next_mode)
            return

        self.auth_busy = True
        self.auth_error = ""
        self.draw()
        proc = subprocess.run(
            ["sudo", "-S", "-k", "-v"],
            input=(self.auth_password + "\n").encode("utf-8"),
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if proc.returncode == 0:
            self.sudo_password = self.auth_password
        self.auth_password = ""
        self.auth_busy = False
        if proc.returncode == 0:
            self._start_sudo_keepalive()
            self.start_pipeline(self.auth_next_mode)
        else:
            self.auth_error = self.t("installer.auth.error_failed")

    def start_pipeline(self, mode):
        self.run_mode = mode
        self.steps = self.build_steps(mode)
        self.active_step_idx = 0
        self.display_progress = 0.0
        self.run_started_at = time.monotonic()
        self.log_lines.clear()
        self.log_scroll = 0
        self.step_failed = False
        self.waiting_input = False
        self.input_buffer = ""
        self.fast_forward = False
        self.state.failed_pkgs = []
        self.screen = "progress"

        if not self.state.preview:
            cache_base = os.path.join(
                os.environ.get("XDG_CACHE_HOME") or os.path.join(os.path.expanduser("~"), ".cache"),
                "flux-installer",
            )
            os.makedirs(cache_base, exist_ok=True)
            self.failed_pkgs_file = os.path.join(cache_base, f".failed_pkgs.{os.getpid()}")
            self.stage_libexec_dir = os.path.join(cache_base, f".libexec.{os.getpid()}")
            os.makedirs(self.stage_libexec_dir, exist_ok=True)
            self.install_log_file = os.path.join(cache_base, "install.log")
            self.state.log_path = self.install_log_file
            with open(self.failed_pkgs_file, "w", encoding="utf-8") as fh:
                fh.write("")
            with open(self.install_log_file, "w", encoding="utf-8") as fh:
                fh.write("")

        self.execute_pipeline()

    def _step_env(self):
        env = os.environ.copy()
        env.update({
            "PROJECT_ROOT": self.state.project_root,
            "FLUX_DIR": os.path.join(self.state.project_root, "src"),
            "I18N_DIR": self.i18n.i18n_dir,
            "REPO_SLUG": self.state.repo_slug,
            "INSTALL_STATE": self.state.install_state,
            "OLD_VERSION": self.state.old_version,
            "TARGET_VERSION": self.state.target_version,
            "TARGET_COMMIT": self.state.target_commit,
            "OLD_COMMIT": self.state.old_commit,
            "TELEMETRY_ID": self.state.telemetry_id,
            "ENABLE_TELEMETRY": "true" if self.state.enable_telemetry else "false",
            "OPT_SDDM": "true" if self.state.opt_sddm else "false",
            "REPLACE_DM": "true" if self.state.replace_dm else "false",
            "SDDM_WAYLAND": "true" if self.state.sddm_wayland else "false",
            "INSTALL_FULL_WALLPAPERS": "true" if self.state.install_full_wallpapers else "false",
            "IS_REINSTALL": "true" if self.state.is_reinstall else "false",
            "DO_UNINSTALL": "true" if self.state.do_uninstall else "false",
            "SELECTED_COMPOSITORS_STR": " ".join(self.state.selected_compositors),
            "OPTIONAL_PKGS_STR": " ".join(self.state.optional_selected),
            "FLUX_FAILED_PKGS_FILE": self.failed_pkgs_file,
            "FLUX_STAGE_LIBEXEC_DIR": getattr(self, "stage_libexec_dir", ""),
            "FLUX_INSTALLER": "1",
            "SUDO_PROMPT": SUDO_PROMPT_MARKER,
        })
        return env

    def _append_log(self, line):
        clean = strip_ansi(line).rstrip()
        if not clean:
            return
        self.log_lines.append(clean)
        if not self.state.preview and self.install_log_file:
            try:
                with open(self.install_log_file, "a", encoding="utf-8") as fh:
                    fh.write(clean + "\n")
            except Exception:
                pass

    def _parse_step_progress(self, step, line, tracker):
        clean = strip_ansi(line).strip()
        if not clean:
            return
        wp_match = WP_PROGRESS_RE.search(clean)
        if wp_match:
            cur = int(wp_match.group(2))
            tot = max(1, int(wp_match.group(3)))
            step.sub_ratio = cur / tot
            step.sub_text = f"{cur}/{tot}"
            return
        if step.id == "deps":
            mc = MISSING_COUNT_RE.search(clean)
            if mc:
                tracker["total"] = max(1, int(mc.group(1)))
                tracker["done"] = 0
                tracker.pop("fetched", None)
                tracker["installed"] = set()
                step.sub_ratio = 0.05
                step.sub_text = f"0/{tracker['total']}"
                return
            if self._track_pacman_package(step, clean, tracker):
                return
            if "Installing " in clean or clean.startswith(":: "):
                pm = INSTALLING_PKG_RE.search(clean)
                if pm:
                    pkg = pm.group(1)
                    if pkg.lower() not in ("system", "the"):
                        tracker["current"] = pkg
                        tot = tracker.get("total", 0)
                        done = tracker.get("done", 0)
                        step.sub_text = f"{pkg} ({done}/{tot})" if tot > 0 else pkg
            if "[ OK ]" in clean or "[ FAILED ]" in clean:
                tot = tracker.get("total", 0)
                if tot > 0:
                    tracker["done"] = min(tot, tracker.get("done", 0) + 1)
                    step.sub_ratio = max(step.sub_ratio, min(0.95, tracker["done"] / tot))
                    cur_pkg = tracker.get("current", "")
                    step.sub_text = f"{cur_pkg} ({tracker['done']}/{tot})" if cur_pkg else f"{tracker['done']}/{tot}"

    def _track_pacman_package(self, step, clean, tracker):
        tot = tracker.get("total", 0)
        if tot <= 0:
            return False
        dl = PACMAN_DL_TOTAL_RE.search(clean)
        if dl:
            tracker["fetched"] = max(tracker.get("fetched", 0.0), min(100, int(dl.group(1))) / 100)
        else:
            txn = PACMAN_TXN_LINE_RE.match(clean)
            if not txn:
                return False
            name = next((tok for tok in txn.group(1).split() if self.state.package_installed.get(tok) is False), None)
            if name is None:
                return False
            tracker.setdefault("installed", set()).add(name)
            tracker["current"] = name
        installed = len(tracker.get("installed", ()))
        if "fetched" in tracker:
            ratio = 0.05 + 0.45 * tracker["fetched"] + 0.45 * installed / tot
        else:
            ratio = 0.05 + 0.9 * installed / tot
        step.sub_ratio = max(step.sub_ratio, min(0.95, ratio))
        cur = tracker.get("current", "")
        count = f"({max(installed, tracker.get('done', 0))}/{tot})"
        step.sub_text = f"{cur} {count}" if cur else count
        return True

    def _handle_progress_key(self, key, master_fd=None):
        if key is None:
            return
        if self.waiting_input and master_fd is not None:
            if key == "ENTER":
                os.write(master_fd, (self.input_buffer + "\n").encode("utf-8"))
                if not self.input_masked:
                    self._append_log("> " + self.input_buffer)
                self.input_buffer = ""
                self.input_masked = False
                self.waiting_input = False
            elif key == "BACKSPACE":
                self.input_buffer = self.input_buffer[:-1]
            elif key == "CTRL_C":
                os.write(master_fd, b"\x03")
                self.input_buffer = ""
                self.input_masked = False
                self.waiting_input = False
            elif key == "SPACE":
                self.input_buffer += " "
            elif len(key) == 1 and ord(key) >= 32:
                self.input_buffer += key
            return
        if key in ("l", "L"):
            self.log_expanded = not self.log_expanded
            self.log_scroll = 0
        elif self.log_expanded and key in ("UP", "k", "K"):
            self.log_scroll += 1
        elif self.log_expanded and key in ("DOWN", "j", "J"):
            self.log_scroll = max(0, self.log_scroll - 1)
        elif self.log_expanded and key == "PGUP":
            self.log_scroll += 8
        elif self.log_expanded and key == "PGDN":
            self.log_scroll = max(0, self.log_scroll - 8)
        elif self.state.preview and key in ("f", "F"):
            self.fast_forward = True

    def _run_preview_step(self, step, events):
        step_start = time.monotonic()
        for delay, msg, sub_ratio, sub_text in events:
            step.sub_ratio = sub_ratio
            if sub_text:
                step.sub_text = sub_text
            self._append_log(msg)
            wait_until = time.monotonic() + (0.02 if self.fast_forward else delay)
            while time.monotonic() < wait_until:
                step.duration = time.monotonic() - step_start
                now = time.monotonic()
                if now - self.last_spinner_tick >= 0.08:
                    self.spinner_idx += 1
                    self.last_spinner_tick = now
                self.draw()
                key = self.term.read_key(timeout=0.04)
                self._handle_progress_key(key)
                if self.fast_forward:
                    break
        step.duration = time.monotonic() - step_start
        return 0

    def _wait_for_echo_off(self, fd, timeout=2.0):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            try:
                if not termios.tcgetattr(fd)[3] & termios.ECHO:
                    return True
            except termios.error:
                return False
            time.sleep(0.01)
        return False

    def _run_real_step(self, step):
        runner = os.path.join(self.state.modules_dir, "step_runner.sh")
        master_fd, slave_fd = pty.openpty()
        try:
            winsize = struct.pack("HHHH", max(24, self.term.rows), max(80, self.term.cols), 0, 0)
            fcntl.ioctl(slave_fd, termios.TIOCSWINSZ, winsize)
        except Exception:
            pass

        proc = subprocess.Popen(
            ["bash", runner, step.id],
            stdin=slave_fd,
            stdout=slave_fd,
            stderr=slave_fd,
            env=self._step_env(),
            close_fds=True,
            start_new_session=True,
        )
        os.close(slave_fd)
        flags = fcntl.fcntl(master_fd, fcntl.F_GETFL)
        fcntl.fcntl(master_fd, fcntl.F_SETFL, flags | os.O_NONBLOCK)

        partial = ""
        pending_cr = False
        last_output_at = time.monotonic()
        step_start = time.monotonic()
        tracker = {}

        try:
            while True:
                step.duration = time.monotonic() - step_start
                now = time.monotonic()
                if now - self.last_spinner_tick >= 0.08:
                    self.spinner_idx += 1
                    self.last_spinner_tick = now

                rlist = [master_fd, self.term.in_fd]
                try:
                    ready, _, _ = select.select(rlist, [], [], 0.05)
                except InterruptedError:
                    ready = []

                if master_fd in ready:
                    try:
                        chunk = os.read(master_fd, 4096)
                    except OSError:
                        chunk = b""
                    if chunk:
                        last_output_at = time.monotonic()
                        self.waiting_input = False
                        text = chunk.decode("utf-8", errors="replace")
                        for ch in text:
                            if pending_cr:
                                pending_cr = False
                                if ch != "\n" and partial:
                                    self._parse_step_progress(step, partial, tracker)
                                    partial = ""
                            if ch == "\n":
                                self._append_log(partial)
                                self._parse_step_progress(step, partial, tracker)
                                partial = ""
                            elif ch == "\r":
                                pending_cr = True
                            else:
                                partial += ch
                        if SUDO_PROMPT_MARKER in partial:
                            partial = partial.replace(SUDO_PROMPT_MARKER, "")
                            if self.sudo_password and self._wait_for_echo_off(master_fd):
                                os.write(master_fd, (self.sudo_password + "\n").encode("utf-8"))
                            else:
                                self._append_log(self.t("installer.auth.prompt"))
                                self.input_buffer = ""
                                self.input_masked = True
                                self.waiting_input = True

                if self.term.in_fd in ready:
                    key = self.term.read_key(timeout=0.0)
                    self._handle_progress_key(key, master_fd=master_fd)

                if partial and not pending_cr and (time.monotonic() - last_output_at) > 1.2:
                    clean_partial = strip_ansi(partial).strip()
                    if clean_partial and PROMPT_RE.search(clean_partial):
                        if not self.waiting_input:
                            self._append_log(clean_partial)
                            self.input_masked = "password" in clean_partial.lower()
                            self.waiting_input = True

                self.draw()

                if proc.poll() is not None:
                    while True:
                        try:
                            rem = os.read(master_fd, 4096)
                            if not rem:
                                break
                            partial += rem.decode("utf-8", errors="replace")
                        except OSError:
                            break
                    for line in partial.splitlines():
                        self._append_log(line)
                        self._parse_step_progress(step, line, tracker)
                    break
        finally:
            try:
                os.close(master_fd)
            except OSError:
                pass

        step.duration = time.monotonic() - step_start
        self.waiting_input = False
        return proc.returncode

    def _await_failure_decision(self):
        self.step_failed = True
        self.log_expanded = True
        self.fail_btn_idx = 0
        while True:
            self.draw()
            key = self.term.read_key(timeout=0.08)
            if key is None:
                continue
            if key in ("LEFT", "h", "H", "SHIFT_TAB"):
                self.fail_btn_idx = (self.fail_btn_idx - 1) % 3
            elif key in ("RIGHT", "l", "L", "TAB"):
                self.fail_btn_idx = (self.fail_btn_idx + 1) % 3
            elif key in ("UP", "k", "K"):
                self.log_scroll += 1
            elif key in ("DOWN", "j", "J"):
                self.log_scroll = max(0, self.log_scroll - 1)
            elif key in ("ENTER", "SPACE"):
                self.step_failed = False
                return ("retry", "continue", "abort")[self.fail_btn_idx]
            elif key in ("ESC", "q", "Q", "CTRL_C"):
                self.step_failed = False
                return "abort"

    def execute_pipeline(self):
        simulator = PreviewSimulator(self.state, self.run_mode) if self.state.preview else None
        idx = 0
        aborted = False
        while idx < len(self.steps):
            step = self.steps[idx]
            self.active_step_idx = idx
            if step.status == "skipped":
                idx += 1
                continue
            step.status = "running"
            step.sub_ratio = -1.0
            step.sub_text = ""
            self.draw()
            if self.state.preview:
                rc = self._run_preview_step(step, simulator.step_scripts.get(step.id, []))
            else:
                rc = self._run_real_step(step)
            if rc == 0:
                step.status = "done"
                step.sub_ratio = 1.0
                idx += 1
            else:
                step.status = "failed"
                decision = self._await_failure_decision()
                if decision == "retry":
                    step.status = "pending"
                    continue
                if decision == "continue":
                    idx += 1
                    continue
                aborted = True
                break

        self.run_total_duration = time.monotonic() - self.run_started_at
        self._stop_sudo_keepalive()
        self._stop_prefetch()
        self.sudo_password = ""

        if not self.state.preview and self.failed_pkgs_file and os.path.isfile(self.failed_pkgs_file):
            try:
                with open(self.failed_pkgs_file, "r", encoding="utf-8") as fh:
                    self.state.failed_pkgs = [ln.strip() for ln in fh if ln.strip()]
                os.remove(self.failed_pkgs_file)
            except Exception:
                pass

        if aborted:
            self.state.action_result = "aborted"
            return

        self.display_progress = 1.0
        self.draw()
        if not self.fast_forward:
            time.sleep(0.25)
        self.complete_btn_idx = 0
        self.screen = "complete"

    def handle_main_key(self, key):
        actions = self.main_actions()
        if key in ("CTRL_C", "ESC", "q", "Q"):
            self.state.action_result = "exit"
            return False

        if self.state.preview and key in ("s", "S"):
            order = ("current", "fresh", "legacy")
            nxt = order[(order.index(self.state.install_state) + 1) % len(order)] if self.state.install_state in order else "current"
            self.state.install_state = nxt
            self.main_action_idx = 0
            mode_label = self.t(f"installer.ui.mode_{nxt}")
            self.set_toast(self.t("installer.ui.preview_mode_switched", mode=mode_label), kind="info", duration=2.2)
            return True

        if key == "1":
            self.open_packages()
            return True
        if key == "2":
            self.comp_cursor = 0
            self.screen = "compositors"
            return True
        if key == "3":
            self.sddm_cursor = 0
            self.screen = "sddm"
            return True
        if key == "4":
            self.main_focus_section = "config"
            self.main_config_idx = 3
            self.state.install_full_wallpapers = not self.state.install_full_wallpapers
            return True
        if key == "5":
            self.main_focus_section = "config"
            self.main_config_idx = 4
            self.state.enable_telemetry = not self.state.enable_telemetry
            return True
        if key == "6":
            self.begin_action("update" if self.state.install_state == "current" else "install")
            return self.state.action_result != "aborted"
        if key == "7":
            if self.state.install_state == "current":
                self.begin_action("reinstall")
                return self.state.action_result != "aborted"
            self.state.action_result = "exit"
            return False
        if key == "8" and self.state.install_state == "current":
            self.state.action_result = "exit"
            return False
        if key == "9" and self.state.install_state == "current":
            self.uninstall_cursor = 0
            self.screen = "uninstall_confirm"
            return True

        if self.main_focus_section == "config":
            if key in ("UP", "k", "K"):
                if self.main_config_idx > 0:
                    self.main_config_idx -= 1
                else:
                    self.main_focus_section = "actions"
                    self.main_action_idx = min(self.main_action_idx, len(actions) - 1)
            elif key in ("DOWN", "j", "J"):
                if self.main_config_idx < 4:
                    self.main_config_idx += 1
                else:
                    self.main_focus_section = "actions"
                    self.main_action_idx = min(self.main_action_idx, len(actions) - 1)
            elif key == "TAB":
                self.main_focus_section = "actions"
                self.main_action_idx = 0
            elif key in ("LEFT", "RIGHT", "h", "H", "l", "L"):
                if self.main_config_idx == 3:
                    self.state.install_full_wallpapers = not self.state.install_full_wallpapers
                elif self.main_config_idx == 4:
                    self.state.enable_telemetry = not self.state.enable_telemetry
                elif key in ("RIGHT", "l", "L"):
                    self._activate_main_config()
            elif key in ("ENTER", "SPACE"):
                self._activate_main_config()
        else:
            if key in ("UP", "k", "K"):
                self.main_focus_section = "config"
                self.main_config_idx = 4
            elif key in ("DOWN", "j", "J"):
                self.main_focus_section = "config"
                self.main_config_idx = 0
            elif key in ("LEFT", "h", "H", "SHIFT_TAB"):
                self.main_action_idx = (self.main_action_idx - 1) % len(actions)
            elif key in ("RIGHT", "l", "L", "TAB"):
                self.main_action_idx = (self.main_action_idx + 1) % len(actions)
            elif key in ("ENTER", "SPACE"):
                aid = actions[self.main_action_idx][0]
                if aid == "exit":
                    self.state.action_result = "exit"
                    return False
                if aid == "uninstall":
                    self.uninstall_cursor = 0
                    self.screen = "uninstall_confirm"
                else:
                    self.begin_action(aid)
                    if self.state.action_result == "aborted":
                        return False
        return True

    def _activate_main_config(self):
        if self.main_config_idx == 0:
            self.open_packages()
        elif self.main_config_idx == 1:
            self.comp_cursor = 0
            self.screen = "compositors"
        elif self.main_config_idx == 2:
            self.sddm_cursor = 0
            self.screen = "sddm"
        elif self.main_config_idx == 3:
            self.state.install_full_wallpapers = not self.state.install_full_wallpapers
        elif self.main_config_idx == 4:
            self.state.enable_telemetry = not self.state.enable_telemetry

    def open_packages(self):
        self.pkg_tab = 0
        self.pkg_cursor = 0
        self.pkg_scroll = 0
        self.pkg_query = ""
        self.pkg_searching = False
        self.screen = "packages"

    def handle_packages_key(self, key):
        if self.pkg_searching:
            if key == "ESC":
                if self.pkg_query:
                    self.pkg_query = ""
                    self.pkg_cursor = 0
                    self.pkg_scroll = 0
                else:
                    self.pkg_searching = False
                return True
            if key == "ENTER":
                self.pkg_searching = False
                return True
            if key == "BACKSPACE":
                self.pkg_query = self.pkg_query[:-1]
                self.pkg_cursor = 0
                self.pkg_scroll = 0
                return True
            if key == "CTRL_C":
                self.pkg_searching = False
                self.screen = "main"
                return True
            if len(key) == 1 and ord(key) >= 32:
                self.pkg_query += key
                self.pkg_cursor = 0
                self.pkg_scroll = 0
                return True
            return True

        n_tabs = 4 if self.state.optional_catalog else 3
        count = self.pkg_item_count()
        if key in ("SPACE", " ") and self.pkg_tab == PKG_TAB_OPTIONAL:
            self.toggle_optional_at_cursor()
        elif key in ("ESC", "q", "Q", "ENTER"):
            self.screen = "main"
        elif key == "/":
            self.pkg_searching = True
        elif key in ("LEFT", "h", "H", "SHIFT_TAB"):
            self.pkg_tab = (self.pkg_tab - 1) % n_tabs
            self.pkg_cursor = 0
            self.pkg_scroll = 0
        elif key in ("RIGHT", "l", "L", "TAB"):
            self.pkg_tab = (self.pkg_tab + 1) % n_tabs
            self.pkg_cursor = 0
            self.pkg_scroll = 0
        elif key in ("UP", "k", "K"):
            if count:
                self.pkg_cursor = max(0, self.pkg_cursor - 1)
        elif key in ("DOWN", "j", "J"):
            if count:
                self.pkg_cursor = min(count - 1, self.pkg_cursor + 1)
        elif key == "PGUP":
            if count:
                self.pkg_cursor = max(0, self.pkg_cursor - 8)
        elif key == "PGDN":
            if count:
                self.pkg_cursor = min(count - 1, self.pkg_cursor + 8)
        elif key == "HOME":
            self.pkg_cursor = 0
        elif key == "END" and count:
            self.pkg_cursor = count - 1
        elif key == "BACKSPACE" and self.pkg_query:
            self.pkg_query = self.pkg_query[:-1]
            self.pkg_cursor = 0
            self.pkg_scroll = 0
        return True

    def handle_compositors_key(self, key):
        total = len(COMPOSITORS) + 1
        if key in ("ESC", "q", "Q"):
            self.screen = "main"
        elif key in ("UP", "k", "K"):
            self.comp_cursor = (self.comp_cursor - 1) % total
        elif key in ("DOWN", "j", "J"):
            self.comp_cursor = (self.comp_cursor + 1) % total
        elif key in ("1", "2", "3", "4", "5"):
            idx = int(key) - 1
            self.comp_cursor = idx
            self.toggle_compositor(COMPOSITORS[idx][0])
        elif key == "6":
            self.screen = "main"
        elif key in ("ENTER", "SPACE", "LEFT", "RIGHT"):
            if self.comp_cursor == len(COMPOSITORS):
                if key in ("ENTER", "SPACE"):
                    self.screen = "main"
            else:
                self.toggle_compositor(COMPOSITORS[self.comp_cursor][0])
        return True

    def handle_sddm_key(self, key):
        rows = self.sddm_rows()
        if key in ("ESC", "q", "Q"):
            self.screen = "main"
        elif key in ("UP", "k", "K"):
            self.sddm_cursor = (self.sddm_cursor - 1) % len(rows)
        elif key in ("DOWN", "j", "J"):
            self.sddm_cursor = (self.sddm_cursor + 1) % len(rows)
        elif key in ("ENTER", "SPACE", "LEFT", "RIGHT"):
            row_id = rows[self.sddm_cursor]
            if row_id == "install":
                self.state.opt_sddm = not self.state.opt_sddm
                if self.state.opt_sddm and self.state.current_dm and self.state.current_dm != "sddm":
                    self.state.replace_dm = True
            elif row_id == "replace":
                self.state.replace_dm = not self.state.replace_dm
            elif row_id == "wayland":
                self.state.sddm_wayland = not self.state.sddm_wayland
            elif row_id == "done" and key in ("ENTER", "SPACE"):
                self.screen = "main"
        return True

    def handle_uninstall_confirm_key(self, key):
        if key in ("ESC", "q", "Q", "n", "N", "1"):
            self.screen = "main"
        elif key in ("LEFT", "RIGHT", "UP", "DOWN", "h", "H", "l", "L", "j", "J", "k", "K", "TAB", "SHIFT_TAB"):
            self.uninstall_cursor = 1 - self.uninstall_cursor
        elif key == "2":
            self.begin_action("uninstall")
            return self.state.action_result != "aborted"
        elif key in ("ENTER", "SPACE"):
            if self.uninstall_cursor == 1:
                self.begin_action("uninstall")
                return self.state.action_result != "aborted"
            self.screen = "main"
        return True

    def handle_auth_key(self, key):
        if key in ("ESC", "CTRL_C"):
            self.auth_password = ""
            self.auth_error = ""
            self.screen = "main"
        elif key == "ENTER":
            self.verify_sudo_password()
            if self.state.action_result == "aborted":
                return False
        elif key == "BACKSPACE":
            self.auth_password = self.auth_password[:-1]
            self.auth_error = ""
        elif key == "SPACE":
            self.auth_password += " "
            self.auth_error = ""
        elif len(key) == 1 and ord(key) >= 32:
            self.auth_password += key
            self.auth_error = ""
        return True

    def handle_complete_key(self, key):
        btns = self.complete_buttons()
        if key in ("ESC", "q", "Q", "CTRL_C", "n", "N"):
            self.state.action_result = "exit"
            return False
        if key in ("y", "Y") and self.run_mode != "uninstall":
            if self.state.preview:
                self.set_toast(self.t("installer.ui.preview_reboot_notice"), kind="warn", duration=3.0)
                return True
            self.state.action_result = "reboot"
            return False
        if key in ("LEFT", "h", "H", "SHIFT_TAB"):
            self.complete_btn_idx = (self.complete_btn_idx - 1) % len(btns)
        elif key in ("RIGHT", "l", "L", "TAB"):
            self.complete_btn_idx = (self.complete_btn_idx + 1) % len(btns)
        elif key in ("ENTER", "SPACE"):
            bid = btns[self.complete_btn_idx][0]
            if bid == "exit":
                self.state.action_result = "exit"
                return False
            if bid == "menu":
                self.screen = "main"
                self.main_focus_section = "config"
                self.main_config_idx = 0
                return True
            if bid == "reboot":
                if self.state.preview:
                    self.set_toast(self.t("installer.ui.preview_reboot_notice"), kind="warn", duration=3.0)
                    return True
                self.state.action_result = "reboot"
                return False
        return True

    def run(self):
        prev_handlers = {}
        for sig in (signal.SIGTERM, signal.SIGHUP):
            prev_handlers[sig] = signal.signal(sig, _exit_on_signal)
        self.term.enter()
        try:
            running = True
            dirty = True
            while running:
                if self.term.resized:
                    self.term.resized = False
                    dirty = True
                if self.toast_text and time.monotonic() >= self.toast_until:
                    self.toast_text = ""
                    dirty = True
                if dirty:
                    self.draw()
                    dirty = False
                key = self.term.read_key(timeout=0.08)
                if key is None:
                    continue
                dirty = True
                if self.screen == "main":
                    running = self.handle_main_key(key)
                elif self.screen == "packages":
                    running = self.handle_packages_key(key)
                elif self.screen == "compositors":
                    running = self.handle_compositors_key(key)
                elif self.screen == "sddm":
                    running = self.handle_sddm_key(key)
                elif self.screen == "uninstall_confirm":
                    running = self.handle_uninstall_confirm_key(key)
                elif self.screen == "auth":
                    running = self.handle_auth_key(key)
                elif self.screen == "complete":
                    running = self.handle_complete_key(key)
        finally:
            self._stop_sudo_keepalive()
            self._stop_prefetch()
            for sig, handler in prev_handlers.items():
                signal.signal(sig, handler)
            self.term.leave()
        return self.state.action_result



def _exit_on_signal(signum, frame):
    raise SystemExit(128 + signum)


class SnapshotTerminal:
    """Off-screen terminal used by --snapshot to render frames to a file."""

    graphics_proto = "blocks"
    cell_w = 9
    cell_h = 18

    def __init__(self, cols, rows):
        self.cols = cols
        self.rows = rows
        self.frames = []
        self.resized = False
        self.in_fd = None

    def enter(self):
        pass

    def leave(self):
        pass

    def update_size(self):
        pass

    def render_lines(self, lines, graphic=None):
        self.frames.append(list(lines))

    def read_key(self, timeout=0.05):
        return None


def _simulate_progress(app, mode, running_idx, failed=False):
    app.run_mode = mode
    app.steps = app.build_steps(mode)
    sim = PreviewSimulator(app.state, mode)
    app.log_lines.clear()
    durations = (0.4, 0.9, 38.2, 2.1, 1.7, 1.2, 1.4, 3.3, 2.2, 6.8, 1.9, 0.5)
    for idx, st in enumerate(app.steps):
        if st.status == "skipped":
            continue
        if idx < running_idx:
            st.status = "done"
            st.duration = durations[idx % len(durations)]
            for _d, msg, _r, _t in sim.step_scripts.get(st.id, []):
                app._append_log(msg)
        elif idx == running_idx:
            st.status = "failed" if failed else "running"
            st.duration = 12.4
            events = sim.step_scripts.get(st.id, [])
            for _d, msg, ratio, text in events[: max(1, len(events) // 2)]:
                app._append_log(msg)
                st.sub_ratio = ratio
                st.sub_text = text or st.sub_text
            if failed:
                app._append_log("[ FAILED ] Failed to install gpu-screen-recorder")
    app.active_step_idx = running_idx
    app.run_started_at = time.monotonic() - 74.0
    app.display_progress = app.target_progress()
    app.step_failed = failed
    app.screen = "progress"


def render_snapshots(state, i18n, cols, rows, logo_mode, depth):
    term = SnapshotTerminal(cols, rows)
    app = InstallerTUI(state, i18n, term=term, logo_mode=logo_mode if logo_mode != "auto" else "blocks")
    if depth is not None:
        app.theme = Theme(depth=depth)
    frames = []

    def grab(name):
        app.draw()
        frames.append((name, term.frames[-1]))

    app.screen = "main"
    grab("welcome")
    app.open_packages()
    grab("packages")
    if state.optional_catalog:
        saved = list(state.optional_selected)
        state.optional_selected = [n for n in ("zen-browser-bin", "github-cli", "glab") if n in state.optional_names()]
        app.pkg_tab = PKG_TAB_OPTIONAL
        grab("packages-optional")
        state.optional_selected = saved
    app.screen = "main"
    _simulate_progress(app, "update" if state.install_state == "current" else "install", 2)
    app.spinner_idx = 3
    grab("progress")
    app.log_expanded = True
    grab("progress-log")
    app.log_expanded = False
    _simulate_progress(app, app.run_mode, 2, failed=True)
    app.fail_btn_idx = 0
    grab("progress-failed")
    for st in app.steps:
        if st.status != "skipped":
            st.status = "done"
    app.step_failed = False
    app.state.failed_pkgs = ["gpu-screen-recorder", "satty"]
    app.run_total_duration = 102.0
    app.screen = "complete"
    grab("summary")
    return frames


def parse_args(argv):
    parser = argparse.ArgumentParser(description="Flux interactive terminal installer")
    parser.add_argument("--context", help="Path to JSON context file from install.sh")
    parser.add_argument("--result", help="Path to write JSON result payload")
    parser.add_argument("--preview", "--demo", dest="preview", action="store_true",
                        help="Simulate a full run with zero system changes")
    parser.add_argument("--state", choices=("current", "fresh", "legacy"), default="current", help="Initial simulated install state in preview mode")
    parser.add_argument("--lang", help="Override display language code (e.g. en, ru, de, ua)")
    parser.add_argument("--auth-demo", action="store_true", help="Also preview the sudo authentication modal in preview mode")
    parser.add_argument("--logo-mode", choices=("auto", "kitty", "sixel", "braille", "blocks", "none"), default="auto", help="Logo rendering tier")
    parser.add_argument("--snapshot", metavar="FILE", help="Render demo frames to FILE ('-' for stdout) instead of running interactively")
    parser.add_argument("--size", default="120x36", help="Frame size for --snapshot, as COLSxROWS")
    parser.add_argument("--ansi", action="store_true", help="Keep colour escapes in --snapshot output")
    parser.add_argument("--depth", type=int, choices=(0, 4, 8, 24), default=None, help="Force colour depth")
    return parser.parse_args(argv)


def main(argv=None):
    args = parse_args(argv if argv is not None else sys.argv[1:])
    script_dir = os.path.dirname(os.path.realpath(__file__))
    project_root = os.path.dirname(script_dir)

    if args.context and not args.preview and not args.snapshot:
        state = load_real_state(args.context)
        i18n_dir = os.environ.get("I18N_DIR") or os.path.join(state.project_root, "src", "assets", "languages")
    else:
        state = build_preview_state(project_root, args.state, args.auth_demo)
        i18n_dir = os.path.join(project_root, "src", "assets", "languages")
    i18n = I18n(i18n_dir, lang_override=args.lang)

    if args.snapshot:
        try:
            cols, rows = (int(v) for v in args.size.lower().split("x", 1))
        except ValueError:
            print(f"Invalid --size: {args.size}", file=sys.stderr)
            return 2
        out = []
        for name, frame in render_snapshots(state, i18n, cols, rows, args.logo_mode, args.depth):
            out.append(f"===== {name} ({cols}x{rows}) =====")
            out.extend(ln if args.ansi else strip_ansi(ln).rstrip() for ln in frame)
            out.extend([""] * max(0, rows - len(frame)))
        text = "\n".join(out) + "\n"
        if args.snapshot == "-":
            sys.stdout.write(text)
        else:
            with open(args.snapshot, "w", encoding="utf-8") as fh:
                fh.write(text)
        return 0

    try:
        term = Terminal()
        termios.tcgetattr(term.in_fd)
    except (OSError, termios.error):
        print("flux installer: no interactive terminal available", file=sys.stderr)
        return EXIT_NO_TERMINAL

    app = InstallerTUI(state, i18n, term=term, logo_mode=args.logo_mode)
    if args.depth is not None:
        app.theme = Theme(depth=args.depth)
    action = app.run()

    if args.result and not state.preview:
        payload = {
            "action": action,
            "failed_pkgs": state.failed_pkgs,
            "log_path": state.log_path,
        }
        try:
            with open(args.result, "w", encoding="utf-8") as fh:
                json.dump(payload, fh)
        except Exception:
            pass

    if action == "aborted":
        if state.log_path:
            print(i18n.t("installer.ui.progress_log_saved", path=state.log_path), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
