#!/usr/bin/env python3
"""Probes for bin/pleamar-nimbra-merge: merge only the theme, keep the rest."""
import json
import os
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MERGE = os.path.join(ROOT, "bin", "pleamar-nimbra-merge")

THEME = {
    "name": "Pleamar",
    "light": {
        "background": "#ffffff", "sidebar": "#eeeeee", "text": "#111111",
        "sidebar_text": "#666666", "accent": "#478fe6", "gradient_end": "#1b6acb",
        "alert": "#ea6d76", "star": "#f5c211", "done": "#2ec27e",
        "sidebar_icons_plain": False,
    },
    "dark": {
        "background": "#1e1e1e", "sidebar": "#242424", "text": "#ffffff",
        "sidebar_text": "#aaaaaa", "accent": "#478fe6", "gradient_end": "#1b6acb",
        "alert": "#ea6d76", "star": "#f5c211", "done": "#2ec27e",
        "sidebar_icons_plain": False,
    },
}


class NimbraMergeTest(unittest.TestCase):
    def run_merge(self, theme, settings, env_extra=None):
        d = tempfile.mkdtemp()
        tp, sp = os.path.join(d, "theme.json"), os.path.join(d, "settings.json")
        with open(tp, "w") as f:
            json.dump(theme, f)
        if settings is not None:
            with open(sp, "w") as f:
                json.dump(settings, f)
        env = dict(os.environ)
        env.update(env_extra or {})
        r = subprocess.run([MERGE, tp, sp], env=env, capture_output=True, text=True)
        out = None
        if os.path.exists(sp):
            with open(sp) as f:
                out = json.load(f)
        return r.returncode, out

    def test_preserves_other_keys_and_sets_theme(self):
        settings = {
            "signature": "hello", "signatures": [{"name": "Work", "html": "<b>x</b>"}],
            "accounts": [{"id": "a1", "email": "a@example.com"}],
            "theme_colors": "night", "custom_colors": {"dark": {"accent": "#000000"}},
            "some_future_key": {"nested": True},
        }
        code, out = self.run_merge(THEME, settings)
        self.assertEqual(code, 0)
        self.assertEqual(out["theme_colors"], "custom")
        self.assertEqual(out["custom_colors"]["dark"]["accent"], "#478fe6")
        self.assertEqual(out["custom_colors"]["light"]["background"], "#ffffff")
        self.assertEqual(out["signature"], "hello")
        self.assertEqual(out["signatures"], settings["signatures"])
        self.assertEqual(out["accounts"], settings["accounts"])
        self.assertEqual(out["some_future_key"], {"nested": True})
        self.assertNotIn("name", out["custom_colors"])

    def test_backup_keeps_original_once(self):
        settings = {"signature": "original", "theme_colors": "night"}
        d = tempfile.mkdtemp()
        sp = os.path.join(d, "settings.json")
        with open(sp, "w") as f:
            json.dump(settings, f)
        tp = os.path.join(d, "theme.json")
        with open(tp, "w") as f:
            json.dump(THEME, f)
        self.assertEqual(subprocess.run([MERGE, tp, sp]).returncode, 0)
        with open(sp + ".pleamar-orig") as f:
            self.assertEqual(json.load(f), settings)
        # A second merge must not overwrite the backup with our theme.
        self.assertEqual(subprocess.run([MERGE, tp, sp]).returncode, 0)
        with open(sp + ".pleamar-orig") as f:
            self.assertEqual(json.load(f), settings)

    def test_creates_file_when_missing(self):
        code, out = self.run_merge(THEME, None)
        self.assertEqual(code, 0)
        self.assertEqual(out["theme_colors"], "custom")
        self.assertEqual(out["custom_colors"]["dark"]["done"], "#2ec27e")

    def test_bad_hex_rejected(self):
        bad = json.loads(json.dumps(THEME))
        bad["dark"]["accent"] = "not-a-colour"
        code, _ = self.run_merge(bad, {"theme_colors": "night"})
        self.assertEqual(code, 2)

    def test_idempotent(self):
        settings = {"theme_colors": "custom", "custom_colors": {}}
        _, first = self.run_merge(THEME, settings)
        code, second = self.run_merge(THEME, first)
        self.assertEqual(code, 0)
        self.assertEqual(first, second)


if __name__ == "__main__":
    unittest.main()
