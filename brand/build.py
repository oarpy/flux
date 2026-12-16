#!/usr/bin/env python3
"""Build every FLUX brand asset from the stroke geometry defined here.

The logo is one continuous pen stroke: the crossbar of the F keeps flowing
and writes "lux". The symbol is the opening gesture of that stroke ("Fl").

Usage: python3 brand/build.py [--check]

Requires rsvg-convert and ImageMagick (magick). Outputs are written into the
repository; --check only verifies the tools and prints what would be built.
"""
from __future__ import annotations

import argparse
import math
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BRAND = ROOT / "brand"

# --- geometry ----------------------------------------------------------------
# Grid: cap height 56, x-height 128, baseline 208. Absolute M/L/H/V/C only.
F_ARM = "M138 56 H100 C74 56 56 74 56 100 V206"
FLOW_L = (
    "M56 142 H118 C160 142 202 118 220 84 C232 60 226 38 208 38"
    " C190 38 182 62 182 100 V176 C182 198 194 208 210 208"
)
FLOW_UX = (
    " C228 208 238 196 242 176 L246 128 V178 C246 198 258 208 274 208"
    " C290 208 302 196 302 178 V128 V184 C302 200 310 208 322 208"
    " C338 208 348 196 356 178 L378 128"
)
X_TAIL = "M330 128 C344 150 362 186 376 204 C384 214 396 214 412 204"
SYMBOL_EXIT = " C222 208 230 204 236 196"

WORDMARK_PATHS = [F_ARM, FLOW_L + FLOW_UX, X_TAIL]
SYMBOL_PATHS = [F_ARM, FLOW_L + SYMBOL_EXIT]
WORDMARK_VIEWBOX = (24, 16, 412, 212)
SYMBOL_VIEWBOX = (26, 3, 240, 240)
WORDMARK_STROKE = 20
SYMBOL_STROKE = 24
SYMBOL_SMALL_STROKE = 30  # 16-32 px cut

CYAN = "#22D3EE"
VIOLET = "#8B5CF6"
INK = "#11111B"
PAPER = "#F5F5F4"
LIGHT_MARK = "#6D28D9"  # navbar logo on light backgrounds
DARK_MARK = "#C4B5FD"   # navbar logo on dark backgrounds
CANDY_RED = "#D7263D"
BANNER_TINTS = {"violet": ("#8B5CF6", "#C084FC"), "blue": ("#22D3EE", "#3B82F6"),
                "amber": ("#F59E0B", "#F97316"), "olive": ("#84CC16", "#22C55E")}


# --- svg helpers -------------------------------------------------------------
def _grad(gid: str, vb, a=CYAN, b=VIOLET) -> str:
    x, y, w, h = vb
    return (f'<linearGradient id="{gid}" gradientUnits="userSpaceOnUse" x1="{x + w * 0.08:g}" y1="{y + h * 0.1:g}" '
            f'x2="{x + w * 0.95:g}" y2="{y + h * 0.95:g}"><stop offset="0" stop-color="{a}"/>'
            f'<stop offset="1" stop-color="{b}"/></linearGradient>')


def stroke_group(paths, width, paint, extra="") -> str:
    body = "".join(f'<path d="{d}"{extra}/>' for d in paths)
    return (f'<g fill="none" stroke="{paint}" stroke-width="{width}" stroke-linecap="round" '
            f'stroke-linejoin="round">{body}</g>')


def svg_doc(vb, body, size=None, title="FLUX", defs="") -> str:
    x, y, w, h = vb
    if size is None:
        size = (w, h)
    d = f"<defs>{defs}</defs>" if defs else ""
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{x:g} {y:g} {w:g} {h:g}" '
            f'width="{size[0]:g}" height="{size[1]:g}"><title>{title}</title>{d}{body}</svg>\n')


def mark(kind: str, paint: str = "#000000", stroke=None, gradient=None, size=None) -> str:
    paths, vb, sw = ((SYMBOL_PATHS, SYMBOL_VIEWBOX, SYMBOL_STROKE) if kind == "symbol"
                     else (WORDMARK_PATHS, WORDMARK_VIEWBOX, WORDMARK_STROKE))
    defs = ""
    if gradient:
        defs = _grad("g", vb, *gradient)
        paint = "url(#g)"
    return svg_doc(vb, stroke_group(paths, stroke or sw, paint), size=size, defs=defs)


def candy(kind: str, size=None) -> str:
    """Festive variant: candy-cane stripes along the stroke."""
    paths, vb, sw = ((SYMBOL_PATHS, SYMBOL_VIEWBOX, SYMBOL_STROKE) if kind == "symbol"
                     else (WORDMARK_PATHS, WORDMARK_VIEWBOX, WORDMARK_STROKE))
    body = stroke_group(paths, sw, CANDY_RED)
    body += stroke_group(paths, sw * 0.86, "#FFFFFF", ' stroke-dasharray="9 13" stroke-linecap="butt"')
    sparkles = "".join(
        f'<path d="M{cx} {cy - r} L{cx + r * 0.28} {cy - r * 0.28} L{cx + r} {cy} L{cx + r * 0.28} {cy + r * 0.28} '
        f'L{cx} {cy + r} L{cx - r * 0.28} {cy + r * 0.28} L{cx - r} {cy} L{cx - r * 0.28} {cy - r * 0.28} Z" fill="#F6C945"/>'
        for cx, cy, r in ((236, 30, 9), (40, 214, 7), (250, 150, 6), (120, 22, 5))
    )
    return svg_doc(vb, body + sparkles, size=size)


# --- path length / partial strokes (for animations) --------------------------
def _segments(d):
    toks = re.findall(r"[MLHVC]|-?\d+(?:\.\d+)?", d)
    i, cur, cmd, out = 0, (0.0, 0.0), None, []
    while i < len(toks):
        if toks[i] in "MLHVC":
            cmd = toks[i]
            i += 1
        if cmd == "M":
            cur = (float(toks[i]), float(toks[i + 1])); i += 2; cmd = "L"
        elif cmd in "LHV":
            if cmd == "L":
                p = (float(toks[i]), float(toks[i + 1])); i += 2
            elif cmd == "H":
                p = (float(toks[i]), cur[1]); i += 1
            else:
                p = (cur[0], float(toks[i])); i += 1
            out.append(("L", cur, p)); cur = p
        elif cmd == "C":
            v = [float(t) for t in toks[i:i + 6]]; i += 6
            p = (v[4], v[5]); out.append(("C", cur, (v[0], v[1]), (v[2], v[3]), p)); cur = p
    return out


def path_length(d: str, n: int = 120) -> float:
    total = 0.0
    for s in _segments(d):
        if s[0] == "L":
            total += math.dist(s[1], s[2])
            continue
        _, p0, p1, p2, p3 = s
        prev = p0
        for k in range(1, n + 1):
            t = k / n
            u = 1 - t
            q = tuple(u**3 * a + 3 * u * u * t * b + 3 * u * t * t * c + t**3 * e for a, b, c, e in zip(p0, p1, p2, p3))
            total += math.dist(prev, q)
            prev = q
    return total


def partial(paths, start: float, end: float, extra: str = ""):
    """Dash attributes that show the stroke between arc-length fractions [start, end] of the whole pen path."""
    lengths = [path_length(d) for d in paths]
    total = sum(lengths)
    a, b = start * total, end * total
    acc, out = 0.0, []
    for d, l in zip(paths, lengths):
        s, e = max(0.0, a - acc), min(l, b - acc)
        acc += l
        if e <= s:
            continue
        # dashoffset instead of a leading zero-length dash: round caps would paint a dot there
        out.append(f'<path d="{d}" stroke-dasharray="{e - s:.2f} {l + 100:.2f}" stroke-dashoffset="{-s:.2f}"{extra}/>')
    return "".join(out)


# --- rendering ---------------------------------------------------------------
def run(*cmd):
    subprocess.run([str(c) for c in cmd], check=True)


def render(svg: str, out: Path, width: int, height: int | None = None, background: str | None = None):
    out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", suffix=".svg", delete=False) as fh:
        fh.write(svg)
        tmp = fh.name
    try:
        args = ["rsvg-convert", "-w", width]
        if height:
            args += ["-h", height]
        if background:
            args += ["-b", background]
        png = out if out.suffix == ".png" else out.with_suffix(".tmp.png")
        run(*args, tmp, "-o", png)
        if png != out:
            run("magick", png, "-quality", "92", out)
            png.unlink()
    finally:
        Path(tmp).unlink()


def write(path: Path, text: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def animated_gif(out: Path, size: int, kind: str, festive: bool):
    """Pen writes the mark, a highlight runs along it, then the ink flows away."""
    paths, vb, sw = ((SYMBOL_PATHS, SYMBOL_VIEWBOX, SYMBOL_STROKE) if kind == "symbol"
                     else (WORDMARK_PATHS, WORDMARK_VIEWBOX, WORDMARK_STROKE))
    x, y, w, h = vb
    pad = max(w, h) * 0.14
    side = max(w, h) + pad * 2
    square = (x + w / 2 - side / 2, y + h / 2 - side / 2, side, side)
    ease = lambda t: 1 - (1 - t) ** 3
    timeline = []  # (start, end, highlight) fractions
    write_f, hold_f, leave_f, rest_f = 24, 22, 18, 8
    for i in range(write_f):
        timeline.append((0.0, ease((i + 1) / write_f), None))
    for i in range(hold_f):
        timeline.append((0.0, 1.0, i / (hold_f - 1)))
    for i in range(leave_f):
        timeline.append((ease((i + 1) / leave_f), 1.0, None))
    for _ in range(rest_f):
        timeline.append((1.0, 1.0, None))

    with tempfile.TemporaryDirectory() as td:
        frames = []
        for n, (a, b, hl) in enumerate(timeline):
            if festive:
                body = (f'<g fill="none" stroke="{CANDY_RED}" stroke-width="{sw}" stroke-linecap="round" '
                        f'stroke-linejoin="round">{partial(paths, a, b)}</g>')
                defs = ""
            else:
                defs = _grad("g", vb)
                body = (f'<g fill="none" stroke="url(#g)" stroke-width="{sw}" stroke-linecap="round" '
                        f'stroke-linejoin="round">{partial(paths, a, b)}</g>')
            if hl is not None:
                c = hl * 1.1 - 0.05
                body += (f'<g fill="none" stroke="#FFFFFF" stroke-opacity="0.55" stroke-width="{sw * 0.45:g}" '
                         f'stroke-linecap="round" stroke-linejoin="round">{partial(paths, max(0, c - 0.05), min(1, max(0.0001, c)))}</g>')
            if festive and b > a:
                body += _candy_dashes(paths, a, b, sw)
            svg = svg_doc(square, body, size=(size, size), defs=defs)
            f = Path(td) / f"f{n:03d}.png"
            render(svg, f, size)
            frames.append(f)
        # Hard alpha keeps GIF edges clean on any background.
        run("magick", "-delay", "4", "-loop", "0", "-dispose", "background", *frames,
            "-channel", "A", "-threshold", "45%", "+channel", "-colors", "48", "-fuzz", "1.5%",
            "-layers", "OptimizeTransparency", out)


def _candy_dashes(paths, a, b, sw):
    """White stripes on the visible part of a festive stroke."""
    lengths = [path_length(d) for d in paths]
    total = sum(lengths)
    lo, hi = a * total, b * total
    acc, out = 0.0, []
    for d, l in zip(paths, lengths):
        s, e = max(0.0, lo - acc), min(l, hi - acc)
        acc += l
        if e <= s:
            continue
        # stripes every 22 units, clipped to the visible window via a dash offset trick
        dashes, pos = [], 0.0
        while pos < l:
            on_s, on_e = max(pos, s), min(pos + 9, e)
            dashes.append((on_s, on_e) if on_e > on_s else None)
            pos += 22
        arr, cursor = [], 0.0
        for seg in dashes:
            if not seg:
                continue
            arr += [seg[0] - cursor, seg[1] - seg[0]]
            cursor = seg[1]
        if not arr:
            continue
        arr = ["0"] + [f"{v:.2f}" for v in arr] + [f"{l + 100:.2f}"]
        out.append(f'<path d="{d}" stroke-dasharray="{" ".join(arr)}"/>')
    return (f'<g fill="none" stroke="#FFFFFF" stroke-width="{sw * 0.86:g}" stroke-linecap="butt" '
            f'stroke-linejoin="round">{"".join(out)}</g>')


def pixel_logo(out: Path):
    """40x44 pixel-art symbol with a stepped two-tone gradient."""
    svg = mark("symbol", gradient=(CYAN, VIOLET), stroke=SYMBOL_SMALL_STROKE)
    with tempfile.TemporaryDirectory() as td:
        big = Path(td) / "big.png"
        render(svg, big, 40)
        run("magick", big, "-background", "none", "-gravity", "center", "-extent", "40x44",
            "-channel", "A", "-threshold", "50%", "+channel", "+dither", "-colors", "5", "-strip", out)


def banner(out: Path, tint, width=1920, height=845, light=True):
    a, b = tint
    bg = "#FFFFFF" if light else INK
    text = "#1F1F2E" if light else "#E2E8F0"
    wx, wy, ww, wh = WORDMARK_VIEWBOX
    scale = 0.62 * height / wh
    tx = width / 2 - (wx + ww / 2) * scale
    ty = height * 0.44 - (wy + wh / 2) * scale
    flow = "".join(
        f'<path d="M-40 {height * (0.72 + i * 0.045):g} C{width * 0.25:g} {height * (0.62 + i * 0.05):g} '
        f'{width * 0.5:g} {height * (0.9 + i * 0.02):g} {width + 40} {height * (0.7 + i * 0.05):g}" '
        f'stroke-opacity="{0.55 - i * 0.09:.2f}"/>'
        for i in range(5)
    )
    tag = _tagline_paths(width / 2, height * 0.84, height * 0.035)
    body = (f'<rect width="{width}" height="{height}" fill="{bg}"/>'
            f'<g fill="none" stroke="url(#bf)" stroke-width="{height * 0.006:g}" stroke-linecap="round">{flow}</g>'
            f'<g transform="translate({tx:g} {ty:g}) scale({scale:g})">'
            f'{stroke_group(WORDMARK_PATHS, WORDMARK_STROKE, "url(#bw)")}</g>{tag.format(color=text)}')
    defs = (f'<linearGradient id="bf" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="{a}" stop-opacity="0"/>'
            f'<stop offset="0.5" stop-color="{a}"/><stop offset="1" stop-color="{b}" stop-opacity="0"/></linearGradient>'
            + _grad("bw", WORDMARK_VIEWBOX, a, b))
    render(svg_doc((0, 0, width, height), body, defs=defs), out, width)


def _tagline_paths(cx, cy, h):
    return (f'<text x="{cx:g}" y="{cy:g}" text-anchor="middle" font-family="Inter, Noto Sans, DejaVu Sans, sans-serif" '
            f'font-size="{h:g}" font-weight="600" letter-spacing="{h * 0.18:g}" fill="{{color}}" opacity="0.8">'
            'A DESKTOP SHELL BUILT FOR YOU</text>')


def signature_data_js() -> str:
    """Stroke geometry for FluxSignature.qml (write-on animation in the shell)."""
    import json

    def entry(paths, vb, sw):
        return {"viewBox": list(vb), "strokeWidth": sw,
                "paths": [{"d": d, "length": round(path_length(d), 2)} for d in paths]}

    data = {"wordmark": entry(WORDMARK_PATHS, WORDMARK_VIEWBOX, WORDMARK_STROKE),
            "symbol": entry(SYMBOL_PATHS, SYMBOL_VIEWBOX, SYMBOL_STROKE)}
    return (".pragma library\n\n// Generated by brand/build.py. Do not edit by hand.\n\n"
            f"var marks = {json.dumps(data, indent=4)};\n")


def website_geometry_ts() -> str:
    """Wordmark geometry for the website hero (AnimatedLogo)."""
    vb = " ".join(f"{v:g}" for v in WORDMARK_VIEWBOX)
    rows = "\n".join(f"  {{d: '{d}', length: {round(path_length(d), 2)}}}," for d in WORDMARK_PATHS)
    return ("// Generated by brand/build.py. Do not edit by hand.\n"
            f"export const WORDMARK_VIEWBOX = '{vb}';\n"
            f"export const WORDMARK_STROKE = {WORDMARK_STROKE};\n"
            "export const WORDMARK_PATHS: ReadonlyArray<{d: string; length: number}> = [\n"
            f"{rows}\n];\n")


def build():
    for tool in ("rsvg-convert", "magick"):
        if not shutil.which(tool):
            sys.exit(f"missing tool: {tool}")

    write(ROOT / "src/quickshell/reusables/display/FluxSignatureData.js", signature_data_js())
    write(ROOT / "website/src/components/AnimatedLogo/geometry.ts", website_geometry_ts())

    # Masters
    write(BRAND / "flux-symbol.svg", mark("symbol"))
    write(BRAND / "flux-symbol-small.svg", mark("symbol", stroke=SYMBOL_SMALL_STROKE))
    write(BRAND / "flux-wordmark.svg", mark("wordmark"))
    write(BRAND / "flux-symbol-gradient.svg", mark("symbol", gradient=(CYAN, VIOLET)))
    write(BRAND / "flux-wordmark-gradient.svg", mark("wordmark", gradient=(CYAN, VIOLET)))

    # Shell
    write(ROOT / "src/assets/logo.svg", mark("symbol", size=(1024, 1024)))
    write(ROOT / "src/assets/logo-wordmark.svg", mark("wordmark"))
    pixel_logo(ROOT / "src/assets/logo-pixel.png")
    animated_gif(ROOT / "src/assets/flux-idle.gif", 200, "symbol", festive=False)
    animated_gif(ROOT / "src/assets/flux-idle-festive.gif", 200, "symbol", festive=True)
    animated_gif(ROOT / "src/assets/flux-rest.gif", 480, "wordmark", festive=False)
    animated_gif(ROOT / "src/assets/flux-rest-festive.gif", 480, "wordmark", festive=True)

    # Installer: white symbol with alpha, tinted by the TUI.
    with tempfile.TemporaryDirectory() as td:
        tmp = Path(td) / "inst.png"
        render(mark("symbol", paint="#FFFFFF"), tmp, 256)
        run("magick", tmp, "-background", "none", "-gravity", "center", "-extent", "256x256", "-strip",
            ROOT / "install/assets/logo-installer.png")

    # Website
    img = ROOT / "website/static/img"
    write(img / "logo.svg", mark("symbol", size=(1024, 1024)))
    write(img / "logo-light.svg", mark("symbol", paint=LIGHT_MARK))
    write(img / "logo-dark.svg", mark("symbol", paint=DARK_MARK))
    render(mark("symbol", gradient=(CYAN, VIOLET)), img / "logo.png", 512)
    static = ROOT / "website/static"
    small = mark("symbol", gradient=(CYAN, VIOLET), stroke=SYMBOL_SMALL_STROKE)
    render(small, static / "favicon-48.png", 48)
    render(mark("symbol", gradient=(CYAN, VIOLET)), static / "favicon-192.png", 192)
    with tempfile.TemporaryDirectory() as td:
        sizes = []
        for s in (16, 32, 48):
            p = Path(td) / f"i{s}.png"
            render(small, p, s)
            sizes.append(p)
        run("magick", *sizes, static / "favicon.ico")
        tile = Path(td) / "tile.png"
        render(svg_doc((0, 0, 180, 180), f'<rect width="180" height="180" rx="40" fill="{INK}"/>'
                       f'<g transform="translate(18 18) scale(0.6)">'
                       f'{stroke_group(SYMBOL_PATHS, SYMBOL_STROKE, "url(#g)")}</g>',
                       defs=_grad("g", SYMBOL_VIEWBOX)), tile, 180)
        shutil.copy(tile, static / "apple-touch-icon.png")
    for name, tint in BANNER_TINTS.items():
        banner(img / f"banners/banner-{name}.webp", tint, light=False)
        banner(img / f"banners/banner-{name}-960.webp", tint, 960, 422, light=False)
    banner(img / "social-card.jpg", BANNER_TINTS["violet"], 1200, 630, light=False)

    # Docs
    banner(ROOT / "docs/assets/banner.png", BANNER_TINTS["violet"], light=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args()
    if args.check:
        for tool in ("rsvg-convert", "magick"):
            print(tool, shutil.which(tool) or "MISSING")
        return
    build()


if __name__ == "__main__":
    main()
