#!/usr/bin/env python3
"""Regression tests for bin/vitreus-wallpaper using fake engine binaries."""
from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ADAPTER = ROOT / "bin" / "vitreus-wallpaper"


class WallpaperAdapterTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory(prefix="vitreus-wallpaper-test-")
        self.addCleanup(self.tmp.cleanup)
        root = Path(self.tmp.name)
        self.root = root
        self.fakebin = root / "bin"
        self.home = root / "home"
        self.data = root / "data"
        self.cache = root / "cache"
        self.runtime = root / "run"
        self.log = root / "calls.log"
        for directory in (self.fakebin, self.home, self.data, self.cache, self.runtime):
            directory.mkdir(parents=True, exist_ok=True)
        os.chmod(self.runtime, 0o700)
        self.poster = root / "poster.jpg"
        self.poster.write_bytes(b"poster")
        self.socket = self.runtime / "feed.sock"
        self.state_path = self.data / "pleamar" / "vitreus" / "wallpaper-engine.json"

        self._write_script(
            "skwd-paper-v2",
            """
cmd = sys.argv[1] if len(sys.argv) > 1 else ""
if cmd == "status":
    source = os.environ.get("FAKE_STATUS_SOURCE", "")
    assignments = []
    if source:
        assignments.append({"source": {"kind": "video", "path": source}, "pid": os.getppid()})
    print(json.dumps({"id": 1, "result": {"assignments": assignments}}))
    raise SystemExit(0)
if cmd == "apply":
    fail = bool(os.environ.get("FAKE_APPLY_FAIL"))
    counter = os.environ.get("FAKE_APPLY_COUNTER")
    if counter:
        try:
            count = int(open(counter).read() or "0")
        except OSError:
            count = 0
        count += 1
        open(counter, "w").write(str(count))
        fail = count <= int(os.environ.get("FAKE_APPLY_FAIL_TIMES", "0"))
    if fail:
        print(json.dumps({"error": {"code": "apply_failed", "message": "simulated apply failure"}}))
        raise SystemExit(1)
    print(json.dumps({"id": 1, "result": {"assignments": []}}))
    raise SystemExit(0)
if cmd == "audio":
    print(json.dumps({"id": 1, "result": {"updated": 1, "assignments": []}}))
    raise SystemExit(0)
print(json.dumps({"id": 1, "result": {}}))
""",
        )
        for name in ("skwd-wall-vk", "skwd-wall-still"):
            self._write_script(name, "raise SystemExit(0)\n")
        self._write_script(
            "yt-dlp",
            """
if os.environ.get("FAKE_YTDLP_FAIL"):
    print("simulated yt-dlp failure", file=sys.stderr)
    raise SystemExit(1)
video = os.environ.get("FAKE_YTDLP_VIDEO", "https://cdn.example/video.mp4")
audio = os.environ.get("FAKE_YTDLP_AUDIO", "https://cdn.example/audio.m4a")
print(video)
if audio:
    print(audio)
""",
        )
        self._write_script("mpvpaper", "raise SystemExit(0)\n")
        self._write_script("pkill", "raise SystemExit(0)\n")
        self._write_script(
            "pgrep",
            'raise SystemExit(int(os.environ.get("FAKE_PGREP_RC", "1")))\n',
        )
        self.env = os.environ.copy()
        self.env.pop("VITREUS_WALLPAPER_ENGINE", None)
        self.env.update(
            {
                "HOME": str(self.home),
                "XDG_DATA_HOME": str(self.data),
                "XDG_CACHE_HOME": str(self.cache),
                "XDG_RUNTIME_DIR": str(self.runtime),
                "WAYLAND_DISPLAY": "wayland-test",
                "PATH": f"{self.fakebin}:{self.env.get('PATH', '/usr/bin:/bin')}",
                "FAKE_CALL_LOG": str(self.log),
            }
        )

    def _write_script(self, name: str, body: str) -> None:
        path = self.fakebin / name
        header = (
            f"#!{sys.executable}\n"
            "import json, os, sys\n"
            'with open(os.environ["FAKE_CALL_LOG"], "a") as log:\n'
            '    log.write(json.dumps({"argv": sys.argv}) + "\\n")\n'
        )
        path.write_text(header + body.lstrip("\n"))
        path.chmod(0o755)

    def run_adapter(self, *args: str, env_extra: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
        env = self.env.copy()
        if env_extra:
            env.update(env_extra)
        return subprocess.run(
            [sys.executable, str(ADAPTER), *args],
            env=env,
            text=True,
            capture_output=True,
            timeout=20,
        )

    def calls(self) -> list[dict]:
        if not self.log.exists():
            return []
        return [json.loads(line) for line in self.log.read_text().splitlines() if line.strip()]

    def clear_calls(self) -> None:
        self.log.write_text("")

    def calls_to(self, name: str) -> list[list[str]]:
        return [call["argv"] for call in self.calls() if Path(call["argv"][0]).name == name]

    def wait_calls_to(self, name: str, count: int = 1, timeout: float = 2.0) -> list[list[str]]:
        deadline = time.time() + timeout
        while len(self.calls_to(name)) < count and time.time() < deadline:
            time.sleep(0.02)
        return self.calls_to(name)

    def skwd_calls(self, verb: str | None = None) -> list[list[str]]:
        calls = self.calls_to("skwd-paper-v2")
        if verb is not None:
            calls = [argv for argv in calls if len(argv) > 1 and argv[1] == verb]
        return calls

    def read_state(self) -> dict:
        return json.loads(self.state_path.read_text())

    def write_state(self, state: dict) -> None:
        self.state_path.parent.mkdir(parents=True, exist_ok=True)
        self.state_path.write_text(json.dumps(state))

    def test_url_with_target_and_audio_goes_to_skwd(self) -> None:
        url = "https://example.com/watch?v=1"
        result = self.run_adapter(
            "video", url, "--poster", str(self.poster), "--mute", "false",
            "--target", "https://cdn.example/v.mp4", "--audio", "https://cdn.example/a.m4a",
            "--socket", str(self.socket),
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        state = self.read_state()
        self.assertEqual(state["kind"], "video")
        self.assertEqual(state["player"], "skwd")
        self.assertEqual(state["path"], url)
        self.assertEqual(state["display"], str(self.poster))
        self.assertEqual(state["source"], "https://cdn.example/v.mp4")
        self.assertEqual(state["audio"], "https://cdn.example/a.m4a")
        self.assertFalse(state["mute"])
        applications = self.skwd_calls("apply")
        self.assertEqual(len(applications), 1)
        self.assertEqual(
            applications[0][2:],
            [
                "*", "https://cdn.example/v.mp4", "--kind", "video", "--layer", "background",
                "--replace-all", "--mute", "false", "--audio-source", "https://cdn.example/a.m4a",
            ],
        )
        self.assertEqual(self.calls_to("yt-dlp"), [])

    def test_url_without_target_is_resolved_with_ytdlp(self) -> None:
        url = "https://example.com/watch?v=2"
        result = self.run_adapter("video", url, "--poster", str(self.poster), "--mute", "true")
        self.assertEqual(result.returncode, 0, result.stderr)
        ytdlp = self.calls_to("yt-dlp")
        self.assertEqual(len(ytdlp), 1)
        self.assertIn("--", ytdlp[0])
        self.assertEqual(ytdlp[0][-1], url)
        applications = self.skwd_calls("apply")
        self.assertEqual(len(applications), 1)
        self.assertIn("https://cdn.example/video.mp4", applications[0])
        self.assertIn("https://cdn.example/audio.m4a", applications[0])
        self.assertLess(
            applications[0].index("--audio-source"),
            applications[0].index("https://cdn.example/audio.m4a"),
        )
        state = self.read_state()
        self.assertEqual(state["source"], "https://cdn.example/video.mp4")
        self.assertEqual(state["audio"], "https://cdn.example/audio.m4a")

    def test_m3u8_skips_ytdlp(self) -> None:
        url = "https://example.com/live.m3u8"
        result = self.run_adapter("video", url, "--poster", str(self.poster), "--mute", "true")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls_to("yt-dlp"), [])
        applications = self.skwd_calls("apply")
        self.assertEqual(len(applications), 1)
        self.assertIn(url, applications[0])
        self.assertNotIn("--audio-source", applications[0])

    def test_ytdlp_failure_falls_back_to_mpvpaper(self) -> None:
        url = "https://example.com/watch?v=dead"
        result = self.run_adapter(
            "video", url, "--poster", str(self.poster), "--mute", "false",
            "--socket", str(self.socket),
            env_extra={"FAKE_YTDLP_FAIL": "1"},
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        state = self.read_state()
        self.assertEqual(state["player"], "mpvpaper")
        self.assertEqual(state["path"], url)
        self.assertEqual(state["socket"], str(self.socket))
        self.assertEqual(self.skwd_calls("apply"), [])
        mpv = self.wait_calls_to("mpvpaper")
        self.assertEqual(len(mpv), 1)
        options = mpv[0][mpv[0].index("-o") + 1]
        self.assertIn("ytdl-format=", options)
        self.assertIn("mute=no", options)
        self.assertIn(f"input-ipc-server={self.socket}", options)
        self.assertEqual(mpv[0][-1], url)

    def test_skwd_apply_failure_falls_back_to_mpvpaper(self) -> None:
        url = "https://example.com/watch?v=fallback"
        result = self.run_adapter(
            "video", url, "--poster", str(self.poster), "--mute", "true",
            "--target", "https://cdn.example/direct.mp4",
            env_extra={"FAKE_APPLY_FAIL": "1"},
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.skwd_calls("apply")), 3)
        state = self.read_state()
        self.assertEqual(state["player"], "mpvpaper")
        mpv = self.wait_calls_to("mpvpaper")
        self.assertEqual(len(mpv), 1)
        options = mpv[0][mpv[0].index("-o") + 1]
        self.assertNotIn("ytdl-format=", options)
        self.assertIn("mute=yes", options)
        self.assertEqual(mpv[0][-1], "https://cdn.example/direct.mp4")

    def test_skwd_apply_retry_recovers_without_mpvpaper(self) -> None:
        counter = self.root / "apply-count"
        url = "https://example.com/watch?v=retry"
        result = self.run_adapter(
            "video", url, "--poster", str(self.poster), "--mute", "true",
            "--target", "https://cdn.example/direct.mp4",
            env_extra={
                "FAKE_APPLY_COUNTER": str(counter),
                "FAKE_APPLY_FAIL_TIMES": "1",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(counter.read_text(), "2")
        self.assertEqual(len(self.skwd_calls("apply")), 2)
        self.assertEqual(self.read_state()["player"], "skwd")
        self.assertEqual(self.calls_to("mpvpaper"), [])

    def test_fallback_stops_previous_skwd_video(self) -> None:
        self.write_state(
            {"kind": "video", "path": "https://example.com/old",
             "display": str(self.poster), "player": "skwd",
             "source": "https://cdn.example/old.mp4", "mute": True}
        )
        url = "https://example.com/watch?v=fallback-new"
        result = self.run_adapter(
            "video", url, "--poster", str(self.poster), "--mute", "true",
            "--target", "https://cdn.example/new.mp4",
            env_extra={"FAKE_APPLY_FAIL": "1"},
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.skwd_calls("apply")), 3)
        stops = [argv for argv in self.skwd_calls() if len(argv) > 1 and argv[1] == "stop"]
        self.assertEqual(len(stops), 1)
        self.assertEqual(len(self.wait_calls_to("mpvpaper")), 1)
        self.assertEqual(self.read_state()["player"], "mpvpaper")

    def test_sound_controls_skwd_audio_and_state(self) -> None:
        url = "https://example.com/watch?v=sound"
        self.run_adapter(
            "video", url, "--poster", str(self.poster), "--mute", "true",
            "--target", "https://cdn.example/v.mp4",
        )
        self.assertTrue(self.read_state()["mute"])
        self.clear_calls()
        result = self.run_adapter("sound", "on")
        self.assertEqual(result.returncode, 0, result.stderr)
        audio = self.skwd_calls("audio")
        self.assertEqual(audio[-1][2:], ["*", "--mute", "false"])
        self.assertFalse(self.read_state()["mute"])
        self.clear_calls()
        result = self.run_adapter("sound", "off")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.skwd_calls("audio")[-1][2:], ["*", "--mute", "true"])
        self.assertTrue(self.read_state()["mute"])

    def test_alive_checks_the_worker_source(self) -> None:
        url = "https://example.com/watch?v=alive"
        self.run_adapter(
            "video", url, "--poster", str(self.poster), "--mute", "true",
            "--target", "https://cdn.example/v.mp4",
        )
        self.clear_calls()
        result = self.run_adapter(
            "alive", url, env_extra={"FAKE_STATUS_SOURCE": "https://cdn.example/v.mp4"},
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.skwd_calls("status")), 1)
        self.assertEqual(
            self.run_adapter("alive", "https://example.com/other",
                             env_extra={"FAKE_STATUS_SOURCE": "https://cdn.example/v.mp4"}).returncode,
            1,
        )
        self.assertEqual(
            self.run_adapter("alive", url, env_extra={"FAKE_STATUS_SOURCE": ""}).returncode,
            1,
        )

    def test_restore_resolves_url_and_keeps_mute(self) -> None:
        url = "https://example.com/watch?v=restore"
        self.write_state(
            {"kind": "video", "path": url, "display": str(self.poster),
             "player": "skwd", "mute": False}
        )
        result = self.run_adapter(
            "restore",
            env_extra={
                "FAKE_YTDLP_VIDEO": "https://cdn.example/restored-v.mp4",
                "FAKE_YTDLP_AUDIO": "https://cdn.example/restored-a.m4a",
            },
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        applications = self.skwd_calls("apply")
        self.assertEqual(len(applications), 1)
        self.assertIn("https://cdn.example/restored-v.mp4", applications[0])
        self.assertIn("https://cdn.example/restored-a.m4a", applications[0])
        self.assertIn("--mute", applications[0])
        self.assertEqual(applications[0][applications[0].index("--mute") + 1], "false")
        state = self.read_state()
        self.assertEqual(state["source"], "https://cdn.example/restored-v.mp4")
        self.assertEqual(state["audio"], "https://cdn.example/restored-a.m4a")
        self.assertFalse(state["mute"])

    def test_old_state_alive_and_poster_skip_still_work(self) -> None:
        self.write_state(
            {"kind": "video", "path": "/tmp/clip.mp4", "display": str(self.poster),
             "player": "skwd"}
        )
        self.clear_calls()
        alive = self.run_adapter(
            "alive", "/tmp/clip.mp4", env_extra={"FAKE_STATUS_SOURCE": "/tmp/clip.mp4"},
        )
        self.assertEqual(alive.returncode, 0, alive.stderr)
        self.clear_calls()
        image = self.run_adapter(
            "img", str(self.poster), env_extra={"FAKE_STATUS_SOURCE": "/tmp/clip.mp4"},
        )
        self.assertEqual(image.returncode, 0, image.stderr)
        self.assertEqual(self.skwd_calls("apply"), [])
        self.assertEqual(self.read_state()["kind"], "video")
        self.clear_calls()
        restored = self.run_adapter("restore")
        self.assertEqual(restored.returncode, 0, restored.stderr)
        applications = self.skwd_calls("apply")
        self.assertEqual(len(applications), 1)
        self.assertIn("/tmp/clip.mp4", applications[0])
        self.assertEqual(
            applications[0][applications[0].index("--mute") + 1], "true",
        )
        self.assertEqual(self.read_state()["source"], "/tmp/clip.mp4")

    def test_sound_on_local_mpvpaper_is_an_error(self) -> None:
        self.write_state(
            {"kind": "video", "path": "/tmp/clip.mp4", "display": str(self.poster),
             "player": "mpvpaper", "mute": True}
        )
        result = self.run_adapter("sound", "on")
        self.assertEqual(result.returncode, 1)
        self.assertIn("only available for video links", result.stderr)
        self.assertEqual(self.calls_to("mpvpaper"), [])
        self.assertTrue(self.read_state()["mute"])

    def test_stop_video_restores_the_poster(self) -> None:
        url = "https://example.com/watch?v=stop"
        self.run_adapter(
            "video", url, "--poster", str(self.poster), "--mute", "true",
            "--target", "https://cdn.example/v.mp4",
        )
        self.clear_calls()
        result = self.run_adapter("stop-video")
        self.assertEqual(result.returncode, 0, result.stderr)
        applications = self.skwd_calls("apply")
        self.assertEqual(len(applications), 1)
        self.assertEqual(
            applications[0][2:],
            ["*", str(self.poster), "--kind", "static", "--layer", "background", "--replace-all"],
        )
        state = self.read_state()
        self.assertEqual(state["kind"], "static")
        self.assertEqual(state["path"], str(self.poster))
        self.assertNotIn("source", state)
        self.assertNotIn("audio", state)


if __name__ == "__main__":
    unittest.main()
