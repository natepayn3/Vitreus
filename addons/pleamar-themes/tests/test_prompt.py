#!/usr/bin/env python3
"""Probes for prompt/pleamar-prompt.zsh and bin/pleamar-prompt-nudge."""
import json
import os
import pty
import select
import subprocess
import tempfile
import time
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NUDGE = os.path.join(ROOT, "bin", "pleamar-prompt-nudge")
PROMPT = os.path.join(ROOT, "prompt", "pleamar-prompt.zsh")
PLM = os.path.join(ROOT, "pleamarthemes.plm")


class PromptTest(unittest.TestCase):
    def test_scene_permits_nudge(self):
        plm = open(PLM).read()
        self.assertIn(
            '"bin/pleamar-prompt-nudge"',
            plm.split("permissions", 1)[1].split("}", 1)[0],
        )

    def test_nudge_no_fifo_and_reader(self):
        with tempfile.TemporaryDirectory() as d:
            env = dict(os.environ, XDG_CACHE_HOME=d, HOME=d)
            self.assertEqual(subprocess.run([NUDGE], env=env).returncode, 0)
            os.makedirs(d + "/pleamar")
            fifo = d + "/pleamar/prompt.fifo"
            os.mkfifo(fifo)
            r = os.open(fifo, os.O_RDONLY | os.O_NONBLOCK)
            try:
                subprocess.run([NUDGE], env=env, check=True, timeout=3)
                deadline = time.time() + 1
                got = b""
                while time.time() < deadline and not got:
                    try:
                        got = os.read(r, 1)
                    except BlockingIOError:
                        time.sleep(0.02)
                self.assertEqual(got, b"x")
            finally:
                os.close(r)

    def test_idle_nudge_does_not_freeze_shell(self):
        home = tempfile.mkdtemp()
        os.makedirs(home + "/.cache")
        env = {
            "HOME": home,
            "XDG_CACHE_HOME": home + "/.cache",
            "TERM": "xterm",
            "PATH": os.environ["PATH"],
            "TMPDIR": home,
        }
        pid, fd = pty.fork()
        if pid == 0:
            os.execve("/usr/bin/zsh", ["zsh", "-f", "-i"], env)

        def drain(t):
            out = b""
            end = time.time() + t
            while time.time() < end:
                r, _, _ = select.select([fd], [], [], 0.02)
                if r:
                    try:
                        chunk = os.read(fd, 65536)
                    except OSError:
                        break
                    if not chunk:
                        break
                    out += chunk
            return out

        try:
            drain(0.5)
            os.write(fd, b"source " + PROMPT.encode() + b"\n")
            drain(0.5)
            subprocess.run([NUDGE], env=env, check=True, timeout=3)
            drain(0.3)
            os.write(fd, b"echo STILL_ALIVE\n")
            self.assertIn(b"STILL_ALIVE", drain(1.5))
        finally:
            try:
                os.kill(pid, 9)
            except OSError:
                pass

    def test_idle_nudge_repaints_new_theme(self):
        home = tempfile.mkdtemp()
        os.makedirs(home + "/.cache")
        os.makedirs(home + "/.config/oh-my-posh")
        cfg = home + "/.config/oh-my-posh/test.omp.json"
        with open(os.path.join(ROOT, "templates/oh-my-posh/pleamar.omp.json")) as f:
            theme = json.load(f)
        # Render the template with fixed palette values via the engine.
        import subprocess as sp

        lua = (
            'package.path = package.path .. ";./?.luau"'
            'local E = require("engine")'
            'local raw = {ink="#ffffff", faint="#ffffff", mint="#478fe6",'
            ' mintlo="#1b6acb", minthi="#7db0ee", onmint="#1f1f1f",'
            ' tint="#1e1e1e", panel="#1e1e1e", deep="#141414", off="#3d3846",'
            ' alert="#ea6d76"}'
            'print(E.render(dofile("templates.luau")["oh-my-posh/pleamar-theme"], E.Palette.new(raw)))'
        )
        rendered = sp.run(
            ["lua5.4", "-e", lua], cwd=ROOT, capture_output=True, text=True, check=True
        ).stdout
        theme = json.loads(rendered)
        theme["palette"]["color0"] = "#111111"
        with open(cfg, "w") as f:
            json.dump(theme, f, indent=2)
        env = {
            "HOME": home,
            "XDG_CACHE_HOME": home + "/.cache",
            "TERM": "xterm",
            "PATH": os.environ["PATH"],
            "TMPDIR": home,
        }
        pid, fd = pty.fork()
        if pid == 0:
            os.execve("/usr/bin/zsh", ["zsh", "-f", "-i"], env)

        def drain(t):
            out = b""
            end = time.time() + t
            while time.time() < end:
                r, _, _ = select.select([fd], [], [], 0.02)
                if r:
                    try:
                        chunk = os.read(fd, 65536)
                    except OSError:
                        break
                    if not chunk:
                        break
                    out += chunk
            return out

        try:
            drain(0.5)
            os.write(fd, f'eval "$(oh-my-posh init zsh --config {cfg})"\n'.encode())
            drain(0.6)
            os.write(fd, b"oh-my-posh enable reload\n")
            drain(0.4)
            os.write(fd, b"source " + PROMPT.encode() + b"\n")
            drain(0.4)
            theme["palette"]["color0"] = "#222222"
            with open(cfg, "w") as f:
                json.dump(theme, f, indent=2)
            subprocess.run([NUDGE], env=env, check=True, timeout=3)
            self.assertIn(b"34;34;34", drain(0.8))
        finally:
            try:
                os.kill(pid, 9)
            except OSError:
                pass


if __name__ == "__main__":
    unittest.main()
