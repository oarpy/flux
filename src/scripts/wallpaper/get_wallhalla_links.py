#!/usr/bin/env python3
"""Wallhalla (https://wallhalla.com) catalogue source for the wallpaper picker.

Wallhalla has no search endpoint, so the catalogue is paged and filtered
locally: an empty query yields the whole catalogue.
"""
import json
import re
import sys
import time
import urllib.parse
import urllib.request

BASE_URL = "https://wallhalla.com"
REFERER = BASE_URL + "/"
USER_AGENT = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
SECTION = "recent"
PAGE_LIMIT = 50
MAX_PAGES = 40
THUMB_WIDTH = 800


MIN_WIDTH, MIN_HEIGHT = 3840, 2160


def catalogue_url(section=SECTION, cursor=None, limit=PAGE_LIMIT):
    params = {"limit": str(limit)}
    if cursor:
        params["cursor"] = cursor
    return f"{BASE_URL}/api/catalogue/{urllib.parse.quote(section)}?" + urllib.parse.urlencode(params)


def fetch_json(url, timeout=10):
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _words(value):
    if isinstance(value, (list, tuple)):
        return " ".join(str(v) for v in value if v)
    return str(value or "")


def matches_query(item, query):
    terms = [t for t in re.split(r"\s+", (query or "").strip().lower()) if t]
    if not terms:
        return True
    haystack = " ".join(
        _words(item.get(key)) for key in ("title", "category", "tags", "topics")
    ).lower().replace("-", " ")
    return all(t.replace("-", " ") in haystack for t in terms)


def slugify(text):
    slug = re.sub(r"[^a-z0-9]+", "-", str(text or "").lower()).strip("-")
    return slug[:60].strip("-")


def thumb_width(widths):
    try:
        available = sorted(int(w) for w in widths or [])
    except (TypeError, ValueError):
        available = []
    if not available:
        return THUMB_WIDTH
    for w in available:
        if w >= THUMB_WIDTH:
            return w
    return available[-1]


def item_to_candidate(item):
    """Map one catalogue item to a picker candidate, or None if unusable.

    Items carrying a license (e.g. CC-BY) need attribution, so they are skipped.
    Only 4K wallpapers (at least 3840x2160) are offered.
    """
    if not isinstance(item, dict) or item.get("license"):
        return None
    uuid = str(item.get("uuid") or "").strip()
    images = item.get("images") or {}
    base = str(images.get("base") or "").strip()
    formats = images.get("formats") or []
    if not re.fullmatch(r"[0-9a-fA-F-]{8,64}", uuid) or not base.startswith("/"):
        return None
    if formats and "webp" not in formats:
        return None
    try:
        width = int(item.get("width") or 0)
        height = int(item.get("height") or 0)
    except (TypeError, ValueError):
        return None
    if width < MIN_WIDTH or height < MIN_HEIGHT:
        return None

    if not base.endswith("/"):
        base += "/"
    title = str(item.get("title") or "").strip()
    ext = str((item.get("original") or {}).get("ext") or "png").lower()
    if not re.fullmatch(r"[a-z0-9]{2,5}", ext):
        ext = "png"
    name = slugify(title) or "wallpaper"
    query = urllib.parse.urlencode({"w": width, "h": height})
    return {
        "thumb": f"{BASE_URL}{base}{thumb_width(images.get('widths'))}.webp",
        "image": f"{BASE_URL}/api/wallpapers/uuid/{uuid}/download?{query}",
        "referer": REFERER,
        "width": width,
        "height": height,
        "title": title,
        "provider": "wallhalla",
        "saveAs": f"wallhalla-{name}-{uuid[:8]}.{ext}",
        "skipReachCheck": True,
        "thumbToJpeg": True,
    }


def iter_wallhalla_results(query, fetch=fetch_json, stop_event=None, status_out=None,
                           section=SECTION, max_pages=MAX_PAGES, retries=3, retry_delay=2):
    """Yield candidates from the catalogue, newest first, filtered by query."""
    status_out = status_out if status_out is not None else {}
    cursor = None
    seen = set()
    emitted = 0
    fetched_any = False
    for _ in range(max_pages):
        if stop_event is not None and stop_event.is_set():
            return
        data = None
        for attempt in range(retries):
            try:
                data = fetch(catalogue_url(section, cursor))
                break
            except Exception:
                if attempt + 1 < retries:
                    time.sleep(retry_delay)
        if not isinstance(data, dict):
            if not fetched_any:
                status_out["state"] = "error"
            break
        fetched_any = True
        for item in data.get("items") or []:
            if not matches_query(item, query):
                continue
            cand = item_to_candidate(item)
            if cand is None or cand["image"] in seen:
                continue
            seen.add(cand["image"])
            emitted += 1
            yield cand
        next_cursor = data.get("nextCursor")
        if not next_cursor or next_cursor == cursor:
            break
        cursor = next_cursor
    if "state" not in status_out:
        status_out["state"] = "done" if emitted > 0 else "empty"


def main():
    query = sys.argv[1] if len(sys.argv) > 1 else ""
    for cand in iter_wallhalla_results(query):
        sys.stdout.write(f"{cand['thumb']}|{cand['image']}\n")
        sys.stdout.flush()


if __name__ == "__main__":
    try:
        main()
    except (BrokenPipeError, KeyboardInterrupt):
        pass
