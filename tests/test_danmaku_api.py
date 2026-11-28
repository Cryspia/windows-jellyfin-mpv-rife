"""Offline routing and cache checks against the installed danmaku helper."""

import importlib.util
import json
import os
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch


HELPER = (Path(__file__).resolve().parents[1] / "jellyfin-mpv-shim-portable"
          / "config/mpv/scripts/dandanplay/danmaku_helper.py")
ROUTE = "/api/v2/search/episodes?anime=test"


@unittest.skipUnless(HELPER.is_file(), "Install the portable danmaku helper first")
class DanmakuApiTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        spec = importlib.util.spec_from_file_location("installed_danmaku_helper", HELPER)
        cls.helper = importlib.util.module_from_spec(spec)
        cls.enterClassContext(patch.dict(sys.modules, {spec.name: cls.helper}))
        spec.loader.exec_module(cls.helper)

    def setUp(self):
        folder = Path(self.enterContext(TemporaryDirectory()))
        self.config = folder / "danmaku-config.json"
        self.creds = folder / "danmaku-credentials.json"
        self.enterContext(patch.multiple(self.helper, CONFIG_FILE=self.config,
                                        CREDENTIALS_FILE=self.creds, CACHE_DIR=folder))
        self.enterContext(patch.dict(os.environ, DANMAKU_API_ROUTE="auto", DANMAKU_CORS_PROXY="",
                                     DANMAKU_APP_ID="", DANMAKU_APP_SECRET=""))

    def configure(self, **fields):
        self.config.write_text(json.dumps(fields), encoding="utf-8")

    def test_custom_base_does_not_send_official_credentials(self):
        self.creds.write_text('{"app_id": "test", "app_secret": "test-secret"}', encoding="utf-8")
        self.configure(api_base=" https://example.test/instance/api/v2/ ",
                       cors_proxy="https://proxy.example.test/cors/")
        cfg = self.helper._load_config()
        with patch.dict(os.environ, DANMAKU_API_ROUTE="api"):
            route = self.helper.routes_for(cfg)[0]
            request = route.request(ROUTE, cfg, self.helper._sign)
        self.assertEqual(request.full_url, f"https://example.test/instance{ROUTE}")
        self.assertNotIn("X-appid", request.headers)
        self.assertNotIn("X-signature", request.headers)

        routes = self.helper.routes_for(cfg)
        self.assertEqual([r.name for r in routes], ["direct"])
        request = routes[0].request(ROUTE, cfg, self.helper._sign)
        self.assertEqual(request.full_url, "https://api.dandanplay.net" + ROUTE)
        self.assertEqual(request.get_header("X-appid"), "test")
        self.assertIsNotNone(request.get_header("X-signature"))

    def test_preserves_original_proxy_on_switch_back(self):
        proxy = "https://proxy.example.test/cors/"
        self.configure(cors_proxy=proxy, api_base="")
        cfg = self.helper._load_config()
        routes = self.helper.routes_for(cfg)
        self.assertEqual([r.name for r in routes], ["cors"])
        self.assertEqual(routes[0].request(ROUTE, cfg, self.helper._sign).full_url,
                         proxy + "https://api.dandanplay.net" + ROUTE)

    def test_rejects_malformed_base(self):
        for value in ("ftp://example.test", "//example.test", "/",
                      "https://user@example.test", "https://example.test?token=oops",
                      "https://example.test:99999", "https://example.test#fragment", 0):
            with self.subTest(value=value):
                self.configure(api_base=value)
                with self.assertRaisesRegex(ValueError, "api_base"):
                    self.helper.routes_for(self.helper._load_config())

    def test_episode_cache_isolated_and_restored(self):
        self.configure(api_base="")
        self.helper.cache_put("show", 1)
        self.configure(api_base="https://a.example.test")
        self.assertIsNone(self.helper.cache_get("show"))
        self.helper.cache_put("show", 2)
        self.configure(api_base="https://b.example.test")
        self.assertIsNone(self.helper.cache_get("show"))
        self.configure(api_base="https://a.example.test/api/v2/")
        self.assertEqual(self.helper.cache_get("show"), 2)
        self.configure(api_base="")
        self.assertEqual(self.helper.cache_get("show"), 1)


if __name__ == "__main__":
    unittest.main()
