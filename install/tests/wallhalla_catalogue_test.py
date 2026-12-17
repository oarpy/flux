#!/usr/bin/env python3
import importlib.util
import sys
import unittest
import urllib.parse
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / "src" / "scripts" / "wallpaper" / "get_wallhalla_links.py"

spec = importlib.util.spec_from_file_location("get_wallhalla_links", SCRIPT)
wallhalla = importlib.util.module_from_spec(spec)
sys.modules["get_wallhalla_links"] = wallhalla
spec.loader.exec_module(wallhalla)


def make_item(uuid="268768f9-dbbf-425f-934c-034f9fec7729", title="Starlit Meadow", **over):
    item = {
        "uuid": uuid,
        "title": title,
        "category": "Anime",
        "tags": ["anime", "night sky", "meadow"],
        "topics": ["anime", "night-sky"],
        "license": None,
        "width": 3840,
        "height": 2160,
        "images": {
            "base": f"/storage/wallpapers/variants/{uuid}/1/",
            "widths": [480, 800, 1200, 1920, 2560, 3840],
            "formats": ["avif", "webp"],
        },
        "original": {"bytes": 22171441, "ext": "png"},
    }
    item.update(over)
    return item


class CandidateTest(unittest.TestCase):
    def test_maps_preview_and_original_download(self):
        cand = wallhalla.item_to_candidate(make_item())
        self.assertEqual(
            cand["thumb"],
            "https://wallhalla.com/storage/wallpapers/variants/268768f9-dbbf-425f-934c-034f9fec7729/1/800.webp",
        )
        self.assertEqual(
            cand["image"],
            "https://wallhalla.com/api/wallpapers/uuid/268768f9-dbbf-425f-934c-034f9fec7729/download?w=3840&h=2160",
        )
        self.assertEqual((cand["width"], cand["height"]), (3840, 2160))
        self.assertEqual(cand["provider"], "wallhalla")
        self.assertEqual(cand["saveAs"], "wallhalla-starlit-meadow-268768f9.png")
        self.assertTrue(cand["skipReachCheck"])
        self.assertTrue(cand["thumbToJpeg"])

    def test_skips_items_that_need_attribution(self):
        self.assertIsNone(wallhalla.item_to_candidate(make_item(license="CC-BY")))

    def test_skips_malformed_items(self):
        self.assertIsNone(wallhalla.item_to_candidate(make_item(uuid="../../etc")))
        self.assertIsNone(wallhalla.item_to_candidate(make_item(width=0)))

    def test_skips_wallpapers_below_4k(self):
        self.assertIsNone(wallhalla.item_to_candidate(make_item(width=2560, height=1440)))
        self.assertIsNone(wallhalla.item_to_candidate(make_item(width=3840, height=1600)))
        self.assertIsNotNone(wallhalla.item_to_candidate(make_item(width=5120, height=2880)))
        self.assertIsNone(wallhalla.item_to_candidate(make_item(images={"base": "", "widths": [800]})))
        self.assertIsNone(wallhalla.item_to_candidate("nope"))

    def test_thumb_falls_back_to_largest_available_width(self):
        item = make_item(images={"base": "/v/abc/1/", "widths": [320, 480], "formats": ["webp"]})
        self.assertTrue(wallhalla.item_to_candidate(item)["thumb"].endswith("/v/abc/1/480.webp"))

    def test_untitled_item_still_gets_a_safe_name(self):
        cand = wallhalla.item_to_candidate(make_item(title="  ", original={"ext": "../x"}))
        self.assertEqual(cand["saveAs"], "wallhalla-wallpaper-268768f9.png")


class QueryTest(unittest.TestCase):
    def test_empty_query_matches_everything(self):
        self.assertTrue(wallhalla.matches_query(make_item(), ""))
        self.assertTrue(wallhalla.matches_query(make_item(), "   "))

    def test_matches_title_tags_topics_and_category(self):
        item = make_item()
        self.assertTrue(wallhalla.matches_query(item, "starlit"))
        self.assertTrue(wallhalla.matches_query(item, "MEADOW anime"))
        self.assertTrue(wallhalla.matches_query(item, "night-sky"))
        self.assertTrue(wallhalla.matches_query(item, "night sky"))
        self.assertFalse(wallhalla.matches_query(item, "cyberpunk"))
        self.assertFalse(wallhalla.matches_query(item, "anime cyberpunk"))


class IterTest(unittest.TestCase):
    def test_pages_with_cursor_filters_and_skips_licensed(self):
        pages = {
            None: {"items": [make_item(uuid="aaaaaaaa-0000", title="Neon City", tags=["city"], topics=[]),
                             make_item(uuid="bbbbbbbb-0000", license="CC-BY")],
                   "nextCursor": "c2"},
            "c2": {"items": [make_item(uuid="cccccccc-0000", title="Quiet Lake", tags=["lake"], topics=[])],
                   "nextCursor": None},
        }
        calls = []

        def fetch(url):
            query = urllib.parse.parse_qs(urllib.parse.urlsplit(url).query)
            cursor = query.get("cursor", [None])[0]
            calls.append(cursor)
            return pages[cursor]

        status = {}
        got = list(wallhalla.iter_wallhalla_results("", fetch=fetch, status_out=status))
        self.assertEqual([c["saveAs"] for c in got],
                         ["wallhalla-neon-city-aaaaaaaa.png", "wallhalla-quiet-lake-cccccccc.png"])
        self.assertEqual(calls, [None, "c2"])
        self.assertEqual(status["state"], "done")

        status = {}
        got = list(wallhalla.iter_wallhalla_results("lake", fetch=fetch, status_out=status))
        self.assertEqual([c["title"] for c in got], ["Quiet Lake"])

        status = {}
        self.assertEqual(list(wallhalla.iter_wallhalla_results("volcano", fetch=fetch, status_out=status)), [])
        self.assertEqual(status["state"], "empty")

    def test_reports_error_when_catalogue_is_unreachable(self):
        def fetch(_url):
            raise OSError("offline")

        status = {}
        got = list(wallhalla.iter_wallhalla_results("", fetch=fetch, status_out=status, retry_delay=0))
        self.assertEqual(got, [])
        self.assertEqual(status["state"], "error")


if __name__ == "__main__":
    unittest.main()
