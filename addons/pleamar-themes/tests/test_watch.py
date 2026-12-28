#!/usr/bin/env python3
"""Tests for bin/pleamar-themes-watch (the on-demand watcher of the add-on).

Run with: python3 tests/test_watch.py   (from the repository root)
"""
import importlib.machinery
import importlib.util
import json
import os
import shutil
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
WATCH = os.path.join(ROOT, "bin", "pleamar-themes-watch")

_loader = importlib.machinery.SourceFileLoader("ptwatch", WATCH)
_spec = importlib.util.spec_from_loader("ptwatch", _loader)
ptwatch = importlib.util.module_from_spec(_spec)
_loader.exec_module(ptwatch)


class WatchTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="ptwatch-")
        self.runtime = os.path.join(self.tmp, "run")
        os.makedirs(self.runtime)
        self.old_runtime = os.environ.get("XDG_RUNTIME_DIR")
        os.environ["XDG_RUNTIME_DIR"] = self.runtime
        self.data = os.path.join(self.tmp, "data")
        os.makedirs(self.data)
        self.palette = os.path.join(self.tmp, "palette.json")
        self.state = os.path.join(self.tmp, "addons-state.json")
        self.scene = os.path.join(self.tmp, "pleamarthemes.plm")
        with open(self.scene, "w") as f:
            f.write("")
        self.w = ptwatch.Watcher(scene=self.scene, data=self.data, palette=self.palette,
                                 state=self.state, addon_id="pleamar-themes",
                                 keeper="/bin/true", tick=0.05)

    def tearDown(self):
        if self.old_runtime is None:
            os.environ.pop("XDG_RUNTIME_DIR", None)
        else:
            os.environ["XDG_RUNTIME_DIR"] = self.old_runtime
        self.w.drop_listener()
        shutil.rmtree(self.tmp, ignore_errors=True)

    def say(self, lines):
        """One `pleamar --say` call: lines on a connection, half-closed, and the replies."""
        a, b = socket.socketpair()
        payload = ("\n".join(lines) + "\n").encode()
        a.sendall(payload)
        a.shutdown(socket.SHUT_WR)
        woke = []
        self.w.handle_conn(b, wake=lambda ls: woke.append(ls))
        reply = b""
        a.settimeout(0.5)
        try:
            while True:
                chunk = a.recv(4096)
                if not chunk:
                    break
                reply += chunk
        except OSError:
            pass
        a.close()
        b.close()
        return woke, reply.decode()

    # ── what wakes the scene and what does not ───────────────────────────────
    def test_slot_open_wakes_and_saves_the_lines(self):
        lines = ["text slot_mon DP-3", "fact slot_open true", "fact slot_w 560.0"]
        woke, reply = self.say(lines)
        self.assertEqual(len(woke), 1)
        self.assertEqual(woke[0], lines)
        self.assertEqual(reply, "")

    def test_slot_closed_does_not_wake(self):
        woke, _ = self.say(["text slot_mon DP-3", "fact slot_open false"])
        self.assertEqual(woke, [])

    def test_palette_fact_wakes(self):
        woke, _ = self.say(["fact pal_ink_r 0.96", "fact pal_panel_g 0.1"])
        self.assertEqual(len(woke), 1)

    def test_room_and_weather_facts_do_not_wake(self):
        woke, _ = self.say(["fact room_t 24", "fact look 8", "fact wx_c 12", "fact slot_x 10"])
        self.assertEqual(woke, [])

    # ── the switch going off ─────────────────────────────────────────────────
    def test_themes_off_stops_and_answers_the_shell(self):
        woke, _ = self.say(["fact themes_off true"])
        self.assertEqual(woke, [])
        self.assertTrue(self.w.stopping)
        woke, reply = self.say(["get themes_off_done"])
        self.assertEqual(reply.strip(), "true")
        self.assertTrue(self.w.stopped_answered)

    def test_themes_off_done_is_false_before_stopping(self):
        _, reply = self.say(["get themes_off_done"])
        self.assertEqual(reply.strip(), "false")

    def test_unknown_get_answers_like_a_scene(self):
        _, reply = self.say(["get something_else"])
        self.assertEqual(reply.strip(), "? I don't know 'something_else'")

    def test_stop_seen_in_the_same_call_answers_done(self):
        woke, reply = self.say(["get themes_off_done", "fact themes_off true"])
        self.assertEqual(woke, [])
        self.assertTrue(self.w.stopping)
        # the get came before the fact in the same call, and still learns it is stopping
        self.assertEqual(reply.strip(), "true")

    # ── reading the shell's state ────────────────────────────────────────────
    def test_stop_file(self):
        self.assertFalse(self.w.stop_file_set())
        with open(self.w.stop_file, "w") as f:
            f.write("1\n")
        self.assertTrue(self.w.stop_file_set())

    def test_enabled_in_state(self):
        self.assertTrue(self.w.enabled_in_state())          # no file: says nothing
        with open(self.state, "w") as f:
            json.dump({"enabled": {"pleamar-themes": True}}, f)
        self.assertTrue(self.w.enabled_in_state())
        with open(self.state, "w") as f:
            json.dump({"enabled": {"other": True}}, f)
        self.assertFalse(self.w.enabled_in_state())
        with open(self.state, "w") as f:
            json.dump({"enabled": {}}, f)
        self.assertFalse(self.w.enabled_in_state())
        with open(self.state, "w") as f:
            f.write('{"enabled": ')                        # mid-write: says nothing
        self.assertTrue(self.w.enabled_in_state())

    def test_state_off_keeps_the_watcher_listening_for_the_stop_order(self):
        # The shell saves addons-state.json right before it sends the stop fact
        # (~25 ms later). A watcher that leaves on the state file alone loses that
        # order: the fact reaches a closed socket and the shell waits its 4 s
        # backstop. The watcher must keep listening through the gap.
        t = threading.Thread(target=self.w.loop, args=(0,), daemon=True)
        t.start()
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline and self.w.listener is None:
            time.sleep(0.02)
        self.assertIsNotNone(self.w.listener, "the watcher never took the socket")
        # the shell saves the state file: the add-on is now "off", the order is ~25 ms away
        with open(self.state, "w") as f:
            json.dump({"enabled": {"other": True}}, f)
        # wait longer than one state-check interval: the watcher must still be up
        time.sleep(0.5)
        self.assertTrue(t.is_alive(),
            "the watcher left on the state file alone and lost the stop order")
        self.assertIsNotNone(self.w.listener,
            "the watcher dropped the socket before the stop order arrived")
        # cleanup: let it leave
        with open(self.w.stop_file, "w") as f:
            f.write("1\n")
        t.join(3)

    def test_stop_order_arriving_after_state_off_is_honoured(self):
        # the exact race: the state file says off and the stop fact lands moments later.
        # The watcher is still listening, so it takes the order instead of losing it.
        t = threading.Thread(target=self.w.loop, args=(0,), daemon=True)
        t.start()
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline and self.w.listener is None:
            time.sleep(0.02)
        with open(self.state, "w") as f:
            json.dump({"enabled": {"other": True}}, f)   # state says off; the fact is in flight
        c = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        c.settimeout(1)
        c.connect(self.w.sock_path)
        c.sendall(b"fact themes_off true\n")
        c.shutdown(socket.SHUT_WR)
        c.close()
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline and not self.w.stopping:
            time.sleep(0.02)
        self.assertTrue(self.w.stopping,
            "the watcher missed the stop fact that arrived after the state file said off")
        with open(self.w.stop_file, "w") as f:
            f.write("1\n")
        t.join(3)

    def test_state_off_without_order_leaves_after_the_grace(self):
        # if the stop fact never arrives the watcher must not hang: after STATE_OFF_GRACE it
        # leaves on its own (themes_off needs no scene cleanup, so there is nothing to wake for)
        old_grace = ptwatch.STATE_OFF_GRACE
        ptwatch.STATE_OFF_GRACE = 0.4
        t = None
        try:
            with open(self.state, "w") as f:
                json.dump({"enabled": {"other": True}}, f)
            t = threading.Thread(target=self.w.loop, args=(0,), daemon=True)
            t.start()
            t.join(3)
            self.assertFalse(t.is_alive(), "the watcher kept running after the grace with no stop order")
            with open(self.w.log_file) as f:
                self.assertIn("the stop order never arrived", f.read())
        finally:
            ptwatch.STATE_OFF_GRACE = old_grace
            if t is not None:
                self.w.drop_listener()

    def test_state_off_with_a_scene_up_leaves_at_once(self):
        # a scene that is up hears the shell's stop order itself: no grace wait needed
        class UpScene(ptwatch.Watcher):
            def scene_up(self):
                return True

        old_grace = ptwatch.STATE_OFF_GRACE
        ptwatch.STATE_OFF_GRACE = 0.1
        w = None
        try:
            with open(self.state, "w") as f:
                json.dump({"enabled": {"other": True}}, f)
            w = UpScene(scene=self.scene, data=self.data, palette=self.palette,
                        state=self.state, addon_id="pleamar-themes", keeper="/bin/true", tick=0.05)
            t = threading.Thread(target=w.loop, args=(0,), daemon=True)
            t.start()
            t.join(3)
            self.assertFalse(t.is_alive(), "the watcher kept listening although a scene was up")
            with open(w.log_file) as f:
                self.assertIn("no longer enabled", f.read())
        finally:
            ptwatch.STATE_OFF_GRACE = old_grace
            if w is not None:
                w.drop_listener()

    def test_resolved_id_from_addons_json(self):
        # a symlinked folder of another name: the shell's addons.json names the id
        with open(os.path.join(self.tmp, "addons.json"), "w") as f:
            json.dump({"addons": [{"id": "pleamar-themes", "scene": self.scene}]}, f)
        w = ptwatch.Watcher(scene=self.scene, data=self.data, palette=self.palette,
                            state=self.state, addon_id=None, keeper="/bin/true", tick=0.05)
        self.assertEqual(w.resolved_id(), "pleamar-themes")
        with open(self.state, "w") as f:
            json.dump({"enabled": {"pleamar-themes": True}}, f)
        self.assertTrue(w.enabled_in_state())

    def test_compositor_gone_is_noticed(self):
        wd = os.path.join(self.runtime, "wayland-test")
        with open(wd, "w") as f:
            f.write("")
        old = os.environ.get("WAYLAND_DISPLAY")
        os.environ["WAYLAND_DISPLAY"] = "wayland-test"
        try:
            w = ptwatch.Watcher(scene=self.scene, data=self.data, palette=self.palette,
                                state=self.state, addon_id="pleamar-themes", keeper="/bin/true")
            self.assertIsNotNone(w.wayland_sig)
            self.assertEqual(w.compositor_sig(), w.wayland_sig)
            os.unlink(wd)
            self.assertNotEqual(w.compositor_sig(), w.wayland_sig)
        finally:
            if old is None:
                os.environ.pop("WAYLAND_DISPLAY", None)
            else:
                os.environ["WAYLAND_DISPLAY"] = old

    def test_palette_signature_changes(self):
        self.assertIsNone(self.w.palette_signature())
        with open(self.palette, "w") as f:
            f.write('{"ink": "#112233"}')
        first = self.w.palette_signature()
        self.assertIsNotNone(first)
        time.sleep(0.01)
        with open(self.palette, "w") as f:
            f.write('{"ink": "#445566"}')
        self.assertNotEqual(self.w.palette_signature(), first)

    def test_auto_mode_turns_over_only_in_auto(self):
        slot = self.w.auto_slot_now()
        self.w.mode = "theme"
        self.w.auto_slot = (slot[0], "other")
        self.assertFalse(self.w.tick_auto())
        self.assertEqual(self.w.auto_slot, slot)
        self.w.mode = "auto"
        self.w.auto_slot = (slot[0], "other")
        self.assertTrue(self.w.tick_auto())
        self.assertFalse(self.w.tick_auto())

    # ── the socket and starting the scene ────────────────────────────────────
    def test_listener_binds_and_scene_up_detects_it(self):
        self.assertFalse(self.w.scene_up())
        self.w.bind_listener()
        self.assertTrue(os.path.exists(self.w.sock_path))
        self.assertFalse(self.w.scene_up())                 # our own listener is not the scene
        self.w.drop_listener()
        self.assertFalse(os.path.exists(self.w.sock_path))

        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(self.w.sock_path)
        srv.listen(1)
        try:
            self.assertTrue(self.w.scene_up())
        finally:
            srv.close()
            os.unlink(self.w.sock_path)

    def test_wake_starts_the_keeper_and_delivers_the_lines(self):
        log = os.path.join(self.tmp, "keeper.log")
        keeper = os.path.join(self.tmp, "fake-keeper")
        with open(keeper, "w") as f:
            f.write('#!/bin/sh\nprintf "%s\\n" "$@" >> "' + log + '"\n')
        os.chmod(keeper, os.stat(keeper).st_mode | stat.S_IXUSR)
        self.w.keeper = keeper
        self.w.drop_listener()

        os.makedirs(self.w.sock_dir, exist_ok=True)
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(self.w.sock_path)
        srv.listen(1)
        srv.settimeout(5)
        got = {}

        got = {"payloads": []}

        def serve():
            end = time.monotonic() + 5
            try:
                while time.monotonic() < end:
                    srv.settimeout(max(0.05, end - time.monotonic()))
                    try:
                        conn, _ = srv.accept()
                    except OSError:
                        break
                    conn.settimeout(1)
                    data = b""
                    try:
                        while True:
                            chunk = conn.recv(4096)
                            if not chunk:
                                break
                            data += chunk
                    except OSError:
                        pass
                    conn.close()
                    if data:
                        got["payloads"].append(data)
                        if b"fact slot_open true" in data:
                            break
            except OSError as e:
                got["error"] = str(e)

        t = threading.Thread(target=serve)
        t.start()
        lines = ["text slot_mon DP-3", "fact slot_open true", "fact slot_x 10.0"]
        self.w.wake(lines)
        t.join(6)
        srv.close()
        if self.w.keeper_proc is not None:
            self.w.keeper_proc.wait(timeout=2)
        # the open is made a real change: slot_open false goes first, then the shell's lines
        self.assertEqual(got.get("payloads"), [b"fact slot_open false\n",
                                               ("\n".join(lines) + "\n").encode()], got)
        time.sleep(0.1)
        with open(log) as f:
            self.assertIn(self.scene, f.read())

    def test_daemon_reports_whether_a_watcher_is_alive(self):
        env = dict(os.environ)
        env["XDG_RUNTIME_DIR"] = self.runtime
        env["XDG_DATA_HOME"] = os.path.join(self.tmp, "share")
        os.makedirs(os.path.join(env["XDG_DATA_HOME"], "pleamar"), exist_ok=True)
        palette = os.path.join(self.tmp, "p.json")
        with open(palette, "w") as f:
            f.write("{}")
        scene = os.path.join(self.tmp, "pleamarthemes.plm")
        with open(scene, "w") as f:
            f.write("")
        cmd = [sys.executable, WATCH, "--daemon", "--scene", scene, "--data", self.data,
               "--palette", palette, "--state", self.state, "--id", "pleamar-themes"]
        first = subprocess.run(cmd, env=env, timeout=10)
        self.assertEqual(first.returncode, 0)                 # this one holds the lock
        sock = os.path.join(self.runtime, "pleamar", "pleamarthemes.sock")
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline and not os.path.exists(sock):
            time.sleep(0.05)
        self.assertTrue(os.path.exists(sock), "the daemon did not listen on the scene's socket")
        second = subprocess.run(cmd, env=env, timeout=10)
        self.assertEqual(second.returncode, 0)                # another one is alive: says 0 too
        with open(self.state, "w") as f:
            json.dump({"enabled": {"other": True}}, f)
        # the watcher keeps listening through STATE_OFF_GRACE before it leaves on an off state
        deadline = time.monotonic() + ptwatch.STATE_OFF_GRACE + 3
        while time.monotonic() < deadline and os.path.exists(sock):
            time.sleep(0.05)
        self.assertFalse(os.path.exists(sock), "the daemon did not leave when the add-on was disabled")
        # with none running, a fresh --daemon starts one again (the add-on back on)
        with open(self.state, "w") as f:
            json.dump({"enabled": {"pleamar-themes": True}}, f)
        third = subprocess.run(cmd, env=env, timeout=10)
        self.assertEqual(third.returncode, 0)
        time.sleep(0.3)
        self.assertTrue(os.path.exists(sock))
        # stop it for the tearDown (state disabled makes it leave)
        with open(self.state, "w") as f:
            json.dump({"enabled": {}}, f)
        deadline = time.monotonic() + ptwatch.STATE_OFF_GRACE + 3
        while time.monotonic() < deadline and os.path.exists(sock):
            time.sleep(0.05)
        self.assertFalse(os.path.exists(sock))

    def test_drop_stale_slot_drops_zero_centre_with_a_real_size(self):
        lines = ["text slot_mon DP-3", "fact slot_open true", "fact slot_x 0.0",
                 "fact slot_y 0.0", "fact slot_w 600.0", "fact slot_h 500.0"]
        self.assertEqual(ptwatch.drop_stale_slot(lines),
                         ["text slot_mon DP-3", "fact slot_open true",
                          "fact slot_w 600.0", "fact slot_h 500.0"])

    def test_drop_stale_slot_keeps_a_real_centre_and_zero_size(self):
        lines = ["fact slot_x 1200.0", "fact slot_y 400.0", "fact slot_w 600.0"]
        self.assertEqual(ptwatch.drop_stale_slot(lines), lines)
        lines = ["fact slot_x 0.0", "fact slot_y 0.0", "fact slot_w 0.0"]
        self.assertEqual(ptwatch.drop_stale_slot(lines), lines)

    def test_drop_stale_slot_edges(self):
        self.assertEqual(ptwatch.drop_stale_slot(["fact slot_w abc", "fact slot_x 0.0"]),
                         ["fact slot_w abc", "fact slot_x 0.0"])
        self.assertEqual(ptwatch.drop_stale_slot(["fact slot_w -1", "fact slot_x 0.0"]),
                         ["fact slot_w -1", "fact slot_x 0.0"])
        self.assertEqual(ptwatch.drop_stale_slot(["fact slot_w nan", "fact slot_x 0.0"]),
                         ["fact slot_w nan", "fact slot_x 0.0"])
        self.assertEqual(ptwatch.drop_stale_slot(["fact slot_w inf", "fact slot_x 0.0"]),
                         ["fact slot_w inf", "fact slot_x 0.0"])
        self.assertEqual(ptwatch.drop_stale_slot(["fact slot_w 600", "fact slot_x 0", "fact slot_y 0"]),
                         ["fact slot_w 600"])
        self.assertEqual(ptwatch.drop_stale_slot(["fact slot_w 600", "fact slot_x 0.0", "fact slot_y 10.0"]),
                         ["fact slot_w 600", "fact slot_y 10.0"])
        self.assertEqual(ptwatch.drop_stale_slot(["fact slot_w 600", "fact slot_x abc", "fact slot_y 0.0"]),
                         ["fact slot_w 600", "fact slot_x abc"])

    def test_deliver_times_out_without_a_scene(self):
        self.w.keeper = "/bin/true"
        t0 = time.monotonic()
        self.assertFalse(self.w.deliver(["fact slot_open true"], timeout=0.3))
        self.assertLess(time.monotonic() - t0, 2.0)


if __name__ == "__main__":
    unittest.main(verbosity=1)
