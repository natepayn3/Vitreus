#!/usr/bin/env python3
"""Tests for bin/vitreus-prism-watch (the on-demand watcher of the add-on).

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
WATCH = os.path.join(ROOT, "bin", "vitreus-prism-watch")

_loader = importlib.machinery.SourceFileLoader("vpwatch", WATCH)
_spec = importlib.util.spec_from_loader("vpwatch", _loader)
vpwatch = importlib.util.module_from_spec(_spec)
_loader.exec_module(vpwatch)


class WatchTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="vpwatch-")
        self.runtime = os.path.join(self.tmp, "run")
        os.makedirs(self.runtime)
        self.old_runtime = os.environ.get("XDG_RUNTIME_DIR")
        os.environ["XDG_RUNTIME_DIR"] = self.runtime
        self.data = os.path.join(self.tmp, "data")
        os.makedirs(self.data)
        self.iris = os.path.join(self.tmp, "iris.json")
        self.state = os.path.join(self.tmp, "addons-state.json")
        self.scene = os.path.join(self.tmp, "vitreus-prism.plm")
        with open(self.scene, "w") as f:
            f.write("")
        self.w = vpwatch.Watcher(scene=self.scene, data=self.data, iris=self.iris,
                                 state=self.state, addon_id="vitreus-prism",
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
    def test_look_fact_wakes_and_saves_the_lines(self):
        lines = ["fact look 5"]
        woke, reply = self.say(lines)
        self.assertEqual(len(woke), 1)
        self.assertEqual(woke[0], lines)
        self.assertEqual(reply, "")

    def test_palette_fact_wakes(self):
        woke, _ = self.say(["fact pal_ink_r 0.96", "fact pal_panel_g 0.1"])
        self.assertEqual(len(woke), 1)

    def test_other_facts_do_not_wake(self):
        woke, _ = self.say(["fact room_t 24", "fact wx_c 12", "text wph_cur /tmp/x"])
        self.assertEqual(woke, [])

    # ── the switch going off: the scene is started to run its cleanup ───────
    def test_prism_off_wakes_for_cleanup_and_marks_stopping(self):
        lines = ["fact prism_off true"]
        woke, _ = self.say(lines)
        self.assertEqual(woke, [lines])
        self.assertTrue(self.w.stopping)

    def test_prism_off_done_is_false_before_stopping(self):
        _, reply = self.say(["get prism_off_done"])
        self.assertEqual(reply.strip(), "false")

    def test_prism_off_done_stays_false_while_the_stop_is_pending(self):
        # stopping is not done: the cleanup has not run (and may never, if the scene
        # never comes up). Claiming true there would lie to the shell.
        self.w.stopping = True
        _, reply = self.say(["get prism_off_done"])
        self.assertEqual(reply.strip(), "false")
        self.assertFalse(self.w.stopped_answered)

    def test_prism_off_done_answers_true_once_the_order_reached_a_scene(self):
        self.w.stopping = True
        self.w.stop_delivered = True
        _, reply = self.say(["get prism_off_done"])
        self.assertEqual(reply.strip(), "true")

    def test_stop_seen_in_the_same_call_does_not_answer_done_yet(self):
        # the order is only being handed over when the reply goes out: not done yet
        woke, reply = self.say(["get prism_off_done", "fact prism_off true"])
        self.assertEqual(reply.strip(), "false")
        self.assertEqual(woke, [["get prism_off_done", "fact prism_off true"]])

    def test_unknown_get_answers_like_a_scene(self):
        _, reply = self.say(["get something_else"])
        self.assertEqual(reply.strip(), "? I don't know 'something_else'")

    def test_stop_order_is_delivered_to_the_scene_that_wakes(self):
        # a fake scene socket: the real wake must hand the stop fact to it, and only
        # then may the watcher claim the stop is done
        os.makedirs(self.w.sock_dir, exist_ok=True)
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(self.w.sock_path)
        srv.listen(4)
        got = []

        def serve():
            end = time.monotonic() + 5
            while time.monotonic() < end:
                srv.settimeout(max(0.05, end - time.monotonic()))
                try:
                    conn, _ = srv.accept()
                except OSError:
                    return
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
                    got.append(data)
                    return

        t = threading.Thread(target=serve)
        t.start()
        a, b = socket.socketpair()
        a.sendall(b"fact prism_off true\n")
        a.shutdown(socket.SHUT_WR)
        woke, stop = self.w.handle_conn(b)
        a.close()
        b.close()
        t.join(6)
        srv.close()
        try:
            os.unlink(self.w.sock_path)
        except OSError:
            pass
        if self.w.keeper_proc is not None:
            self.w.keeper_proc.wait(timeout=2)
        self.assertTrue(stop)
        self.assertTrue(self.w.stop_delivered)
        self.assertEqual(got, [b"fact prism_off true\n"])

    def test_failed_stop_delivery_keeps_the_socket_free_and_leaves_without_done(self):
        # the probe C interleave: the scene never comes up, the order is never delivered.
        # The watcher must not listen again (it would answer the shell's gets itself)
        # and must leave without claiming done.
        class NoScene(vpwatch.Watcher):
            def deliver(self, lines, timeout=None, allow_stopping=False):
                return False

        old_deadline, old_window = vpwatch.STOP_DEADLINE, vpwatch.STOP_RETRY_WINDOW
        vpwatch.STOP_DEADLINE, vpwatch.STOP_RETRY_WINDOW = 0.2, 0.3
        w = None
        try:
            w = NoScene(scene=self.scene, data=self.data, iris=self.iris,
                        state=self.state, addon_id="vitreus-prism", keeper="/bin/true", tick=0.05)
            a, b = socket.socketpair()
            a.sendall(b"fact prism_off true\n")
            a.shutdown(socket.SHUT_WR)
            woke, stop = w.handle_conn(b)
            a.close()
            b.close()
            self.assertTrue(stop)
            self.assertTrue(w.stopping)
            self.assertFalse(w.stop_delivered)

            t = threading.Thread(target=w.loop, args=(0,), daemon=True)
            t.start()
            time.sleep(0.15)
            self.assertIsNone(w.listener, "the watcher listened again while the cleanup was pending")
            self.assertFalse(os.path.exists(w.sock_path))
            t.join(3)
            self.assertFalse(t.is_alive())
            self.assertFalse(w.stopped_answered)
            with open(w.log_file) as f:
                self.assertIn("never reached a scene", f.read())
        finally:
            vpwatch.STOP_DEADLINE, vpwatch.STOP_RETRY_WINDOW = old_deadline, old_window
            if w is not None:
                w.drop_listener()

    def test_stop_delivery_is_retried_within_its_window(self):
        # the first deliver fails (the scene is not up yet); a later one succeeds and
        # the watcher then claims done
        class LateScene(vpwatch.Watcher):
            def __init__(self, *args, **kwargs):
                super().__init__(*args, **kwargs)
                self.attempts = 0

            def deliver(self, lines, timeout=None, allow_stopping=False):
                self.attempts += 1
                if self.attempts < 3:
                    return False
                self.stop_delivered = True
                return True

        old_deadline, old_window = vpwatch.STOP_DEADLINE, vpwatch.STOP_RETRY_WINDOW
        vpwatch.STOP_DEADLINE, vpwatch.STOP_RETRY_WINDOW = 0.2, 2.0
        w = None
        try:
            w = LateScene(scene=self.scene, data=self.data, iris=self.iris,
                          state=self.state, addon_id="vitreus-prism", keeper="/bin/true", tick=0.05)
            a, b = socket.socketpair()
            a.sendall(b"fact prism_off true\n")
            a.shutdown(socket.SHUT_WR)
            w.handle_conn(b)
            a.close()
            b.close()
            self.assertFalse(w.stop_delivered)
            t = threading.Thread(target=w.loop, args=(0,), daemon=True)
            t.start()
            deadline = time.monotonic() + 3
            while time.monotonic() < deadline and not w.stop_delivered:
                time.sleep(0.02)
            self.assertTrue(w.stop_delivered, "the stop order was never redelivered")
            self.assertGreaterEqual(w.attempts, 3)
            t.join(3)
        finally:
            vpwatch.STOP_DEADLINE, vpwatch.STOP_RETRY_WINDOW = old_deadline, old_window
            if w is not None:
                w.drop_listener()

    # ── reading the shell's state ────────────────────────────────────────────
    def test_stop_file(self):
        self.assertFalse(self.w.stop_file_set())
        with open(self.w.stop_file, "w") as f:
            f.write("1\n")
        self.assertTrue(self.w.stop_file_set())

    def test_enabled_in_state(self):
        self.assertTrue(self.w.enabled_in_state())
        with open(self.state, "w") as f:
            json.dump({"enabled": {"vitreus-prism": True}}, f)
        self.assertTrue(self.w.enabled_in_state())
        with open(self.state, "w") as f:
            json.dump({"enabled": {"other": True}}, f)
        self.assertFalse(self.w.enabled_in_state())
        with open(self.state, "w") as f:
            f.write('{"enabled": ')
        self.assertTrue(self.w.enabled_in_state())

    def test_state_off_keeps_listening_then_leaves_on_watch_stop(self):
        # the shell saves the state file right before it sends the stop fact: an "off"
        # state alone must not make the watcher leave into that gap and lose the order
        old_grace = vpwatch.STATE_OFF_GRACE
        vpwatch.STATE_OFF_GRACE = 0.6
        w = None
        try:
            with open(self.state, "w") as f:
                json.dump({"enabled": {"other": True}}, f)
            w = vpwatch.Watcher(scene=self.scene, data=self.data, iris=self.iris,
                                state=self.state, addon_id="vitreus-prism", keeper="/bin/true", tick=0.05)
            t = threading.Thread(target=w.loop, args=(0,), daemon=True)
            t.start()
            deadline = time.monotonic() + 2
            while time.monotonic() < deadline and w.listener is None:
                time.sleep(0.02)
            self.assertIsNotNone(w.listener, "the watcher did not take the socket")
            time.sleep(0.25)
            self.assertTrue(t.is_alive(), "the watcher left while the stop order could still arrive")
            # back on in the state file: the grace restarts from nothing
            with open(self.state, "w") as f:
                json.dump({"enabled": {"vitreus-prism": True}}, f)
            time.sleep(0.6)
            self.assertTrue(t.is_alive(), "the watcher left although the add-on is back on")
            with open(w.stop_file, "w") as f:
                f.write("1\n")
            t.join(3)
            self.assertFalse(t.is_alive(), "the loop did not leave on watch.stop")
        finally:
            vpwatch.STATE_OFF_GRACE = old_grace
            if w is not None:
                w.drop_listener()

    def test_state_off_with_no_stop_order_wakes_the_scene_for_cleanup(self):
        # the order never arrives (lost, or the shell gave up): the watcher hands it
        # to a scene itself so the cleanup still runs, then leaves
        class Recorder(vpwatch.Watcher):
            def __init__(self, *args, **kwargs):
                super().__init__(*args, **kwargs)
                self.wakes = []

            def wake(self, lines):
                self.wakes.append(lines)
                return True

        old_grace = vpwatch.STATE_OFF_GRACE
        vpwatch.STATE_OFF_GRACE = 0.15
        w = None
        try:
            with open(self.state, "w") as f:
                json.dump({"enabled": {"other": True}}, f)
            w = Recorder(scene=self.scene, data=self.data, iris=self.iris,
                         state=self.state, addon_id="vitreus-prism", keeper="/bin/true", tick=0.05)
            t = threading.Thread(target=w.loop, args=(0,), daemon=True)
            t.start()
            deadline = time.monotonic() + 3
            while time.monotonic() < deadline and not w.wakes:
                time.sleep(0.02)
            t.join(3)
            self.assertFalse(t.is_alive(), "the loop did not leave after waking the scene itself")
            self.assertEqual(w.wakes, [["fact prism_off true"]])
            with open(w.log_file) as f:
                self.assertIn("no stop order arrived", f.read())
        finally:
            vpwatch.STATE_OFF_GRACE = old_grace
            if w is not None:
                w.drop_listener()

    def test_stop_order_arriving_during_the_grace_is_honoured(self):
        # the fact lands inside the grace: the normal stop path takes it and the
        # watcher does not wake a scene of its own accord
        class NoScene(vpwatch.Watcher):
            def deliver(self, lines, timeout=None, allow_stopping=False):
                return False

        old_grace = vpwatch.STATE_OFF_GRACE
        old_deadline, old_window = vpwatch.STOP_DEADLINE, vpwatch.STOP_RETRY_WINDOW
        vpwatch.STATE_OFF_GRACE = 1.0
        vpwatch.STOP_DEADLINE, vpwatch.STOP_RETRY_WINDOW = 0.2, 0.3
        w = None
        try:
            with open(self.state, "w") as f:
                json.dump({"enabled": {"other": True}}, f)
            w = NoScene(scene=self.scene, data=self.data, iris=self.iris,
                        state=self.state, addon_id="vitreus-prism", keeper="/bin/true", tick=0.05)
            t = threading.Thread(target=w.loop, args=(0,), daemon=True)
            t.start()
            deadline = time.monotonic() + 2
            while time.monotonic() < deadline and w.listener is None:
                time.sleep(0.02)
            c = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            c.connect(w.sock_path)
            c.sendall(b"fact prism_off true\n")
            c.shutdown(socket.SHUT_WR)
            c.close()
            t.join(3)
            self.assertFalse(t.is_alive(), "the loop did not leave after the stop was taken")
            if w.keeper_proc is not None:
                w.keeper_proc.wait(timeout=2)
            with open(w.log_file) as f:
                log = f.read()
            self.assertIn("the shell is switching the add-on off", log)
            self.assertNotIn("no stop order arrived", log)
        finally:
            vpwatch.STATE_OFF_GRACE = old_grace
            vpwatch.STOP_DEADLINE, vpwatch.STOP_RETRY_WINDOW = old_deadline, old_window
            if w is not None:
                w.drop_listener()

    def test_state_off_with_a_scene_up_leaves_at_once(self):
        # a scene that is up hears the shell's stop order itself: no grace needed
        class UpScene(vpwatch.Watcher):
            def scene_up(self):
                return True

        old_grace = vpwatch.STATE_OFF_GRACE
        vpwatch.STATE_OFF_GRACE = 0.1
        w = None
        try:
            with open(self.state, "w") as f:
                json.dump({"enabled": {"other": True}}, f)
            w = UpScene(scene=self.scene, data=self.data, iris=self.iris,
                        state=self.state, addon_id="vitreus-prism", keeper="/bin/true", tick=0.05)
            t = threading.Thread(target=w.loop, args=(0,), daemon=True)
            t.start()
            t.join(3)
            self.assertFalse(t.is_alive(), "the watcher kept listening although a scene was up")
            with open(w.log_file) as f:
                self.assertIn("the add-on is no longer enabled in addons-state.json; exiting", f.read())
        finally:
            vpwatch.STATE_OFF_GRACE = old_grace
            if w is not None:
                w.drop_listener()

    def test_resolved_id_from_addons_json(self):
        with open(os.path.join(self.tmp, "addons.json"), "w") as f:
            json.dump({"addons": [{"id": "vitreus-prism", "scene": self.scene}]}, f)
        w = vpwatch.Watcher(scene=self.scene, data=self.data, iris=self.iris,
                            state=self.state, addon_id=None, keeper="/bin/true", tick=0.05)
        self.assertEqual(w.resolved_id(), "vitreus-prism")

    def test_resolved_id_matches_through_a_symlink(self):
        # the shell may list the add-on through a symlinked folder: realpath on both
        # sides is what makes the entry the watcher's own
        real = os.path.join(self.tmp, "real-addon")
        os.makedirs(real)
        real_scene = os.path.join(real, "vitreus-prism.plm")
        with open(real_scene, "w") as f:
            f.write("")
        linked = os.path.join(self.tmp, "linked-addon")
        os.symlink(real, linked)
        with open(os.path.join(self.tmp, "addons.json"), "w") as f:
            json.dump({"addons": [{"id": "prism-linked", "scene": os.path.join(linked, "vitreus-prism.plm")}]}, f)
        w = vpwatch.Watcher(scene=real_scene, data=self.data, iris=self.iris,
                            state=self.state, addon_id=None, keeper="/bin/true", tick=0.05)
        self.assertEqual(w.resolved_id(), "prism-linked")

    def test_pleamar_sockets_override_is_respected(self):
        other = os.path.join(self.tmp, "elsewhere")
        os.makedirs(other)
        old = os.environ.get("PLEAMAR_SOCKETS")
        os.environ["PLEAMAR_SOCKETS"] = other
        w = None
        try:
            w = vpwatch.Watcher(scene=self.scene, data=self.data, iris=self.iris,
                                state=self.state, addon_id="vitreus-prism", keeper="/bin/true", tick=0.05)
            self.assertEqual(w.sock_dir, other)
            self.assertEqual(w.sock_path, os.path.join(other, "vitreus-prism.sock"))
            w.bind_listener()
            self.assertTrue(os.path.exists(w.sock_path))
        finally:
            if w is not None:
                w.drop_listener()
            if old is None:
                os.environ.pop("PLEAMAR_SOCKETS", None)
            else:
                os.environ["PLEAMAR_SOCKETS"] = old

    def test_iris_signature_changes(self):
        self.assertIsNone(self.w.iris_signature())
        with open(self.iris, "w") as f:
            f.write('{"theme": "proxy", "look": 12}')
        first = self.w.iris_signature()
        self.assertIsNotNone(first)
        time.sleep(0.01)
        with open(self.iris, "w") as f:
            f.write('{"theme": "retro", "look": 8}')
        self.assertNotEqual(self.w.iris_signature(), first)

    # ── the socket and starting the scene ────────────────────────────────────
    def test_listener_binds_and_scene_up_detects_it(self):
        self.assertFalse(self.w.scene_up())
        self.w.bind_listener()
        self.assertTrue(os.path.exists(self.w.sock_path))
        self.assertFalse(self.w.scene_up())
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
                        break
            except OSError as e:
                got["error"] = str(e)

        t = threading.Thread(target=serve)
        t.start()
        lines = ["fact look 5"]
        self.w.wake(lines)
        t.join(6)
        srv.close()
        if self.w.keeper_proc is not None:
            self.w.keeper_proc.wait(timeout=2)
        self.assertEqual(got.get("payloads"), [("fact look 5\n").encode()], got)
        time.sleep(0.1)
        with open(log) as f:
            self.assertIn(self.scene, f.read())

    def test_deliver_times_out_without_a_scene(self):
        self.assertFalse(self.w.deliver(["fact look 5"], timeout=0.3))

    def test_loop_exits_when_watch_stop_is_written(self):
        t = threading.Thread(target=self.w.loop, args=(0,), daemon=True)
        t.start()
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline and self.w.listener is None:
            time.sleep(0.02)
        self.assertIsNotNone(self.w.listener, "the watcher did not take the scene's socket")
        with open(self.w.stop_file, "w") as f:
            f.write("1\n")
        t.join(3)
        self.assertFalse(t.is_alive(), "the loop did not leave on watch.stop")
        with open(self.w.log_file) as f:
            self.assertIn("watch.stop 1; exiting", f.read())

    def _watcher_with_compositor(self):
        comp = os.path.join(self.runtime, "wayland-test.sock")
        with open(comp, "w") as f:
            f.write("1")
        old_wd = os.environ.get("WAYLAND_DISPLAY")
        os.environ["WAYLAND_DISPLAY"] = "wayland-test.sock"
        w = vpwatch.Watcher(scene=self.scene, data=self.data, iris=self.iris,
                            state=self.state, addon_id="vitreus-prism", keeper="/bin/true", tick=0.05)
        return w, comp, old_wd

    def _restore_wd(self, old_wd):
        if old_wd is None:
            os.environ.pop("WAYLAND_DISPLAY", None)
        else:
            os.environ["WAYLAND_DISPLAY"] = old_wd

    def test_loop_exits_when_the_compositor_socket_gone_or_changes(self):
        # gone
        w, comp, old_wd = self._watcher_with_compositor()
        try:
            self.assertIsNotNone(w.wayland_sig)
            t = threading.Thread(target=w.loop, args=(0,), daemon=True)
            t.start()
            time.sleep(0.1)
            os.unlink(comp)
            t.join(3)
            self.assertFalse(t.is_alive(), "the loop kept running with the compositor gone")
            with open(w.log_file) as f:
                self.assertIn("the compositor is gone", f.read())
        finally:
            self._restore_wd(old_wd)
            w.drop_listener()
            if os.path.exists(comp):
                os.unlink(comp)
        # changed (a new socket took the path: the session restarted under it)
        w, comp, old_wd = self._watcher_with_compositor()
        try:
            t = threading.Thread(target=w.loop, args=(0,), daemon=True)
            t.start()
            time.sleep(0.1)
            os.unlink(comp)
            with open(comp, "w") as f:
                f.write("2")
            t.join(3)
            self.assertFalse(t.is_alive(), "the loop kept running with a changed compositor socket")
        finally:
            self._restore_wd(old_wd)
            w.drop_listener()
            if os.path.exists(comp):
                os.unlink(comp)

    def test_daemon_reports_whether_a_watcher_is_alive(self):
        env = dict(os.environ)
        env["XDG_RUNTIME_DIR"] = self.runtime
        env["XDG_DATA_HOME"] = os.path.join(self.tmp, "share")
        os.makedirs(os.path.join(env["XDG_DATA_HOME"], "pleamar"), exist_ok=True)
        with open(self.iris, "w") as f:
            f.write("{}")
        cmd = [sys.executable, WATCH, "--daemon", "--scene", self.scene, "--data", self.data,
               "--iris", self.iris, "--state", self.state, "--id", "vitreus-prism"]
        first = subprocess.run(cmd, env=env, timeout=10)
        self.assertEqual(first.returncode, 0)
        sock = os.path.join(self.runtime, "pleamar", "vitreus-prism.sock")
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline and not os.path.exists(sock):
            time.sleep(0.05)
        self.assertTrue(os.path.exists(sock), "the daemon did not listen on the scene's socket")
        second = subprocess.run(cmd, env=env, timeout=10)
        self.assertEqual(second.returncode, 0)
        with open(self.state, "w") as f:
            json.dump({"enabled": {"other": True}}, f)
        deadline = time.monotonic() + 4
        while time.monotonic() < deadline and os.path.exists(sock):
            time.sleep(0.05)
        self.assertFalse(os.path.exists(sock), "the daemon did not leave when the add-on was disabled")


if __name__ == "__main__":
    unittest.main(verbosity=1)
