#!/usr/bin/env python3
"""Render the Flux installer mark (install/assets/logo-installer.png) in a terminal.

The mark is treated as a single-colour silhouette: only its coverage (alpha,
or contrast against the background for opaque images) is used, and the shape
is tinted with the Flux cyan -> violet gradient.  Any PNG size or aspect ratio
works; transparent borders are cropped so the mark always fills its box.

Rendering tiers: kitty graphics, sixel, braille (2x4 dots per cell) and
half blocks (1x2 pixels per cell).
"""

import argparse
import base64
import os
import shutil
import struct
import sys
import zlib


BRAND_STOPS = ((34, 211, 238), (139, 92, 246))
RESET = "\x1b[0m"

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
PNG_CHANNELS = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}
ADAM7_PASSES = (
    (0, 0, 8, 8),
    (4, 0, 8, 8),
    (0, 4, 4, 8),
    (2, 0, 4, 4),
    (0, 2, 2, 4),
    (1, 0, 2, 2),
    (0, 1, 1, 2),
)

BRAILLE_BITS = (
    (0x01, 0x08),
    (0x02, 0x10),
    (0x04, 0x20),
    (0x40, 0x80),
)


def detect_color_depth():
    if os.environ.get("NO_COLOR"):
        return 0
    term = os.environ.get("TERM", "").lower()
    if term == "dumb":
        return 0
    colorterm = os.environ.get("COLORTERM", "").lower()
    term_prog = os.environ.get("TERM_PROGRAM", "").lower()
    if colorterm in ("truecolor", "24bit") or any(
        k in term for k in ("kitty", "foot", "alacritty", "ghostty", "wezterm", "direct")
    ) or term_prog in ("wezterm", "ghostty", "iterm.app", "vscode", "hyper"):
        return 24
    if "256color" in term:
        return 8
    return 4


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


def lerp_stops(stops, t):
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


def fg_seq(rgb, depth, t=0.0):
    if depth == 24:
        return f"\x1b[38;2;{rgb[0]};{rgb[1]};{rgb[2]}m"
    if depth == 8:
        return f"\x1b[38;5;{rgb_to_256(*rgb)}m"
    if depth == 4:
        return "\x1b[96m" if t < 0.34 else ("\x1b[94m" if t < 0.67 else "\x1b[95m")
    return ""


def default_logo_png_path():
    return os.path.join(os.path.dirname(os.path.realpath(__file__)), "assets", "logo-installer.png")


def load_logo_png(path=None):
    target = path or default_logo_png_path()
    if not os.path.isfile(target):
        return None
    try:
        with open(target, "rb") as fh:
            return fh.read()
    except OSError:
        return None


def _paeth(a, b, c):
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _unfilter_image(raw, pos, width, height, channels, bit_depth):
    bits_pp = channels * bit_depth
    stride = (width * bits_pp + 7) // 8
    bpp = max(1, bits_pp // 8)
    prev = bytearray(stride)
    rows = []
    for _ in range(height):
        ftype = raw[pos]
        pos += 1
        row = bytearray(raw[pos:pos + stride])
        pos += stride
        if len(row) != stride:
            raise ValueError("truncated scanline")
        if ftype == 1:
            for x in range(bpp, stride):
                row[x] = (row[x] + row[x - bpp]) & 0xFF
        elif ftype == 2:
            for x in range(stride):
                row[x] = (row[x] + prev[x]) & 0xFF
        elif ftype == 3:
            for x in range(stride):
                left = row[x - bpp] if x >= bpp else 0
                row[x] = (row[x] + ((left + prev[x]) >> 1)) & 0xFF
        elif ftype == 4:
            for x in range(stride):
                a = row[x - bpp] if x >= bpp else 0
                c = prev[x - bpp] if x >= bpp else 0
                row[x] = (row[x] + _paeth(a, prev[x], c)) & 0xFF
        elif ftype != 0:
            raise ValueError("bad filter type")
        rows.append(row)
        prev = row
    return rows, pos


def _row_samples(row, count, bit_depth):
    if bit_depth == 8:
        return list(row[:count])
    if bit_depth == 16:
        return [(row[i] << 8) | row[i + 1] for i in range(0, count * 2, 2)]
    per_byte = 8 // bit_depth
    mask = (1 << bit_depth) - 1
    out = []
    for byte in row:
        for k in range(per_byte):
            out.append((byte >> (8 - bit_depth * (k + 1))) & mask)
            if len(out) == count:
                return out
    return out


def decode_png_rgba(data):
    """Decode any non-animated PNG into (width, height, RGBA8 bytes), or None."""
    try:
        return _decode_png_rgba(data)
    except Exception:
        return None


def _decode_png_rgba(data):
    if not data or data[:8] != PNG_SIGNATURE:
        return None
    pos = 8
    width = height = bit_depth = color_type = interlace = 0
    palette = []
    trns = b""
    idat = bytearray()
    total = len(data)
    while pos + 8 <= total:
        length, ctype = struct.unpack(">I4s", data[pos:pos + 8])
        pos += 8
        chunk = data[pos:pos + length]
        pos += length + 4
        if ctype == b"IHDR":
            width, height, bit_depth, color_type, _, _, interlace = struct.unpack(">IIBBBBB", chunk)
        elif ctype == b"PLTE":
            palette = [tuple(chunk[i:i + 3]) for i in range(0, len(chunk) - 2, 3)]
        elif ctype == b"tRNS":
            trns = bytes(chunk)
        elif ctype == b"IDAT":
            idat.extend(chunk)
        elif ctype == b"IEND":
            break
    if width <= 0 or height <= 0 or not idat or color_type not in PNG_CHANNELS:
        return None
    if bit_depth not in (1, 2, 4, 8, 16):
        return None
    if color_type == 3 and not palette:
        return None
    channels = PNG_CHANNELS[color_type]
    raw = zlib.decompress(bytes(idat))
    max_val = (1 << bit_depth) - 1

    def scale(v):
        if bit_depth == 8:
            return v
        if bit_depth == 16:
            return v >> 8
        return (v * 255) // max_val

    trns_gray = struct.unpack(">H", trns[:2])[0] if (color_type == 0 and len(trns) >= 2) else None
    trns_rgb = struct.unpack(">HHH", trns[:6]) if (color_type == 2 and len(trns) >= 6) else None
    pal_alpha = list(trns) if color_type == 3 else []

    out = bytearray(width * height * 4)

    def put_row(row, y, x0, xstep, count):
        samples = _row_samples(row, count * channels, bit_depth)
        for i in range(count):
            s = samples[i * channels:(i + 1) * channels]
            if color_type == 0:
                g = scale(s[0])
                rgba = (g, g, g, 0 if s[0] == trns_gray else 255)
            elif color_type == 2:
                a = 0 if (trns_rgb is not None and tuple(s) == trns_rgb) else 255
                rgba = (scale(s[0]), scale(s[1]), scale(s[2]), a)
            elif color_type == 3:
                idx = s[0]
                r, g, b = palette[idx] if idx < len(palette) else (0, 0, 0)
                rgba = (r, g, b, pal_alpha[idx] if idx < len(pal_alpha) else 255)
            elif color_type == 4:
                g = scale(s[0])
                rgba = (g, g, g, scale(s[1]))
            else:
                rgba = (scale(s[0]), scale(s[1]), scale(s[2]), scale(s[3]))
            d = (y * width + x0 + i * xstep) * 4
            out[d:d + 4] = bytes(rgba)

    pos = 0
    if interlace == 0:
        rows, pos = _unfilter_image(raw, pos, width, height, channels, bit_depth)
        for y, row in enumerate(rows):
            put_row(row, y, 0, 1, width)
    else:
        for xs, ys, xstep, ystep in ADAM7_PASSES:
            pw = (width - xs + xstep - 1) // xstep
            ph = (height - ys + ystep - 1) // ystep
            if pw <= 0 or ph <= 0:
                continue
            rows, pos = _unfilter_image(raw, pos, pw, ph, channels, bit_depth)
            for py, row in enumerate(rows):
                put_row(row, ys + py * ystep, xs, xstep, pw)
    return width, height, bytes(out)


def _resample(values, src_w, src_h, dst_w, dst_h):
    """Area-average a single-channel float grid to dst_w x dst_h."""
    out = []
    for y in range(dst_h):
        y0 = y * src_h / dst_h
        y1 = (y + 1) * src_h / dst_h
        row = []
        for x in range(dst_w):
            x0 = x * src_w / dst_w
            x1 = (x + 1) * src_w / dst_w
            acc = 0.0
            area = 0.0
            for sy in range(int(y0), min(src_h, int(y1) + 1)):
                oy = min(y1, sy + 1) - max(y0, sy)
                if oy <= 0:
                    continue
                base = sy * src_w
                for sx in range(int(x0), min(src_w, int(x1) + 1)):
                    ox = min(x1, sx + 1) - max(x0, sx)
                    if ox <= 0:
                        continue
                    wt = ox * oy
                    acc += values[base + sx] * wt
                    area += wt
            row.append(acc / area if area > 0 else 0.0)
        out.append(row)
    return out


def _sample_rgba(rgba, src_w, src_h, dst_w, dst_h):
    out = []
    for y in range(dst_h):
        y0 = int(y * src_h / dst_h)
        y1 = min(src_h, max(y0 + 1, int((y + 1) * src_h / dst_h)))
        row = []
        for x in range(dst_w):
            x0 = int(x * src_w / dst_w)
            x1 = min(src_w, max(x0 + 1, int((x + 1) * src_w / dst_w)))
            r_sum = g_sum = b_sum = a_sum = cnt = 0
            for sy in range(y0, y1):
                base = sy * src_w * 4
                for sx in range(x0, x1):
                    idx = base + sx * 4
                    a = rgba[idx + 3]
                    a_sum += a
                    if a > 0:
                        r_sum += rgba[idx] * a
                        g_sum += rgba[idx + 1] * a
                        b_sum += rgba[idx + 2] * a
                    cnt += 1
            if cnt == 0 or a_sum == 0:
                row.append((0, 0, 0, 0))
            else:
                row.append((r_sum // a_sum, g_sum // a_sum, b_sum // a_sum, a_sum // cnt))
        out.append(row)
    return out


class LogoMark:
    """A cropped coverage mask of the installer mark, ready to tint and render."""

    def __init__(self, width, height, coverage):
        self.width = width
        self.height = height
        self.coverage = coverage
        self._grid_cache = {}

    @classmethod
    def from_rgba(cls, rgba_info):
        if not rgba_info:
            return None
        w, h, data = rgba_info
        if w <= 0 or h <= 0 or len(data) < w * h * 4:
            return None
        alphas = data[3::4]
        if min(alphas) < 250:
            cov = [a / 255.0 for a in alphas]
        else:
            # Opaque artwork: use contrast against the corner colour.
            br, bgc, bb = data[0], data[1], data[2]
            cov = [
                max(abs(data[i] - br), abs(data[i + 1] - bgc), abs(data[i + 2] - bb)) / 255.0
                for i in range(0, w * h * 4, 4)
            ]
            peak = max(cov) if cov else 0.0
            if peak <= 0.05:
                return None
            cov = [min(1.0, c / peak) for c in cov]

        min_x, min_y, max_x, max_y = w, h, -1, -1
        for y in range(h):
            base = y * w
            for x in range(w):
                if cov[base + x] > 0.08:
                    if x < min_x:
                        min_x = x
                    if x > max_x:
                        max_x = x
                    if y < min_y:
                        min_y = y
                    if y > max_y:
                        max_y = y
        if max_x < 0:
            return None
        cw = max_x - min_x + 1
        ch = max_y - min_y + 1
        cropped = []
        for y in range(min_y, max_y + 1):
            base = y * w
            cropped.extend(cov[base + min_x:base + max_x + 1])
        return cls(cw, ch, cropped)

    @classmethod
    def load(cls, path=None):
        data = load_logo_png(path)
        if not data:
            return None
        return cls.from_rgba(decode_png_rgba(data))

    @property
    def aspect(self):
        return self.width / self.height

    def fit(self, max_cols, max_rows, cell_aspect=2.0):
        """Largest (cols, rows) box that keeps the mark's aspect ratio."""
        if max_cols <= 0 or max_rows <= 0:
            return 0, 0
        cell_aspect = cell_aspect if cell_aspect > 0 else 2.0
        rows = max_rows
        cols = int(round(rows * cell_aspect * self.aspect))
        if cols > max_cols:
            cols = max_cols
            rows = max(1, int(round(cols / (cell_aspect * self.aspect))))
        return max(1, cols), max(1, min(rows, max_rows))

    def grid(self, dst_w, dst_h):
        key = (dst_w, dst_h)
        if key not in self._grid_cache:
            self._grid_cache[key] = _resample(self.coverage, self.width, self.height, dst_w, dst_h)
        return self._grid_cache[key]

    @staticmethod
    def _tint_t(u, v):
        return 0.82 * u + 0.18 * v

    def render_blocks(self, cols, rows, depth=None, stops=BRAND_STOPS, threshold=0.45):
        depth = detect_color_depth() if depth is None else depth
        grid = self.grid(cols, rows * 2)
        lines = []
        for cy in range(rows):
            top = grid[cy * 2]
            bot = grid[cy * 2 + 1]
            out = []
            last = None
            for cx in range(cols):
                t_on = top[cx] >= threshold
                b_on = bot[cx] >= threshold
                if not t_on and not b_on:
                    if last:
                        out.append(RESET)
                    last = None
                    out.append(" ")
                    continue
                ch = "█" if (t_on and b_on) else ("▀" if t_on else "▄")
                t = self._tint_t((cx + 0.5) / cols, (cy + 0.5) / rows)
                seq = fg_seq(lerp_stops(stops, t), depth, t)
                if seq != last:
                    out.append(seq)
                    last = seq
                out.append(ch)
            if last:
                out.append(RESET)
            lines.append("".join(out))
        return lines

    def render_braille(self, cols, rows, depth=None, stops=BRAND_STOPS, threshold=0.4):
        depth = detect_color_depth() if depth is None else depth
        grid = self.grid(cols * 2, rows * 4)
        lines = []
        for cy in range(rows):
            out = []
            last = None
            for cx in range(cols):
                mask = 0
                for dy in range(4):
                    row = grid[cy * 4 + dy]
                    for dx in range(2):
                        if row[cx * 2 + dx] >= threshold:
                            mask |= BRAILLE_BITS[dy][dx]
                if mask == 0:
                    if last:
                        out.append(RESET)
                    last = None
                    out.append(" ")
                    continue
                t = self._tint_t((cx + 0.5) / cols, (cy + 0.5) / rows)
                seq = fg_seq(lerp_stops(stops, t), depth, t)
                if seq != last:
                    out.append(seq)
                    last = seq
                out.append(chr(0x2800 + mask))
            if last:
                out.append(RESET)
            lines.append("".join(out))
        return lines

    def tinted_rgba(self, max_dim=256, stops=BRAND_STOPS):
        scale = min(1.0, max_dim / max(self.width, self.height))
        tw = max(1, int(round(self.width * scale)))
        th = max(1, int(round(self.height * scale)))
        grid = self.grid(tw, th)
        out = bytearray(tw * th * 4)
        for y in range(th):
            v = (y + 0.5) / th
            row = grid[y]
            for x in range(tw):
                a = row[x]
                if a <= 0.0:
                    continue
                r, g, b = lerp_stops(stops, self._tint_t((x + 0.5) / tw, v))
                d = (y * tw + x) * 4
                out[d] = r
                out[d + 1] = g
                out[d + 2] = b
                out[d + 3] = max(0, min(255, int(round(a * 255))))
        return tw, th, bytes(out)

    def kitty_seq(self, row, col, cols, rows, stops=BRAND_STOPS, image_id=101):
        tw, th, rgba = self.tinted_rgba(stops=stops)
        return build_kitty_rgba_seq(tw, th, rgba, row, col, cols, rows, image_id=image_id)

    def sixel_seq(self, px_w, px_h, row, col, stops=BRAND_STOPS):
        return build_sixel_seq(self.tinted_rgba(max_dim=max(px_w, px_h, 1), stops=stops), px_w, px_h, row, col)


def build_kitty_rgba_seq(width, height, rgba, row, col, cols, rows, image_id=101):
    encoded = base64.b64encode(zlib.compress(rgba)).decode("ascii")
    chunk_size = 4096
    chunks = [encoded[i:i + chunk_size] for i in range(0, len(encoded), chunk_size)] or [""]
    parts = [f"\x1b[{row};{col}H"]
    for idx, chunk in enumerate(chunks):
        more = 1 if idx + 1 < len(chunks) else 0
        if idx == 0:
            parts.append(
                f"\x1b_Ga=T,f=32,s={width},v={height},o=z,i={image_id},p=1,c={cols},r={rows},C=1,q=2,m={more};{chunk}\x1b\\"
            )
        else:
            parts.append(f"\x1b_Gm={more};{chunk}\x1b\\")
    return "".join(parts)


def build_kitty_clear_seq():
    return "\x1b_Ga=d,d=a,q=2\x1b\\"


def build_sixel_seq(rgba_info, target_w, target_h, row, col):
    if rgba_info is None or target_w <= 0 or target_h <= 0:
        return ""
    src_w, src_h, rgba = rgba_info
    pixels = _sample_rgba(rgba, src_w, src_h, target_w, target_h)
    palette = []
    pal_index = {}
    indexed = []
    for y in range(target_h):
        row_idx = []
        for x in range(target_w):
            r, g, b, a = pixels[y][x]
            if a < 96:
                row_idx.append(-1)
                continue
            key = ((r >> 4) * 17, (g >> 4) * 17, (b >> 4) * 17)
            ci = pal_index.get(key)
            if ci is None:
                if len(palette) < 64:
                    ci = len(palette) + 1
                    palette.append(key)
                    pal_index[key] = ci
                else:
                    ci = min(
                        range(1, len(palette) + 1),
                        key=lambda i: sum((palette[i - 1][k] - (r, g, b)[k]) ** 2 for k in range(3)),
                    )
            row_idx.append(ci)
        indexed.append(row_idx)

    out = [f"\x1b[{row};{col}H\x1bP0;1;0q\"1;1;{target_w};{target_h}"]
    for ci, (r, g, b) in enumerate(palette, 1):
        out.append(f"#{ci};2;{r * 100 // 255};{g * 100 // 255};{b * 100 // 255}")
    for band_y in range(0, target_h, 6):
        band_colors = {}
        for dy in range(6):
            y = band_y + dy
            if y >= target_h:
                break
            bit = 1 << dy
            for x, ci in enumerate(indexed[y]):
                if ci > 0:
                    band_colors.setdefault(ci, [0] * target_w)[x] |= bit
        first = True
        for ci, arr in band_colors.items():
            if not first:
                out.append("$")
            first = False
            out.append(f"#{ci}")
            x = 0
            while x < target_w:
                val = arr[x]
                run = 1
                while x + run < target_w and arr[x + run] == val:
                    run += 1
                ch = chr(63 + val)
                out.append(f"!{run}{ch}" if run >= 4 else ch * run)
                x += run
        if band_y + 6 < target_h:
            out.append("-")
    out.append("\x1b\\")
    return "".join(out)


def main(argv=None):
    parser = argparse.ArgumentParser(description="Preview the Flux installer mark in the terminal.")
    parser.add_argument("--path", help="PNG to render (defaults to install/assets/logo-installer.png)")
    parser.add_argument("--mode", choices=("blocks", "braille"), default="blocks")
    parser.add_argument("--rows", type=int, default=12, help="Maximum height in terminal rows")
    parser.add_argument("--cols", type=int, default=0, help="Maximum width in terminal columns")
    parser.add_argument("--depth", type=int, choices=(0, 4, 8, 24), default=None)
    args = parser.parse_args(argv)

    mark = LogoMark.load(args.path)
    if mark is None:
        print("Could not load the installer mark.", file=sys.stderr)
        return 1
    term_cols = shutil.get_terminal_size((80, 24)).columns
    max_cols = args.cols if args.cols > 0 else max(1, term_cols - 4)
    cols, rows = mark.fit(max_cols, max(1, args.rows))
    depth = detect_color_depth() if args.depth is None else args.depth
    if args.mode == "braille":
        lines = mark.render_braille(cols, rows, depth)
    else:
        lines = mark.render_blocks(cols, rows, depth)
    pad = " " * max(0, (term_cols - cols) // 2)
    sys.stdout.write("\n".join(pad + ln for ln in lines) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
