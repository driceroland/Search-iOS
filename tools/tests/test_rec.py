"""Argument checks for the simulator recording helper."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "rec.sh"
ZSH = shutil.which("zsh")


@unittest.skipUnless(ZSH, "the recorder uses zsh")
class RecordingTests(unittest.TestCase):
    def run_rec(self, *args):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            commands = root / "bin"
            commands.mkdir()
            log = root / "commands.log"
            for name in ("rm", "mkdir", "xcrun", "pkill", "sleep", "ffmpeg"):
                command = commands / name
                command.write_text('#!/bin/sh\nprintf "%s\\n" "${0##*/}" "$@" >> "$REC_TEST_LOG"\n')
                command.chmod(0o755)
            environment = {
                **os.environ,
                "PATH": f"{commands}{os.pathsep}{os.environ['PATH']}",
                "REC": str(root / "recordings"),
                "REC_TEST_LOG": str(log),
                "SIM": "test-simulator",
            }
            result = subprocess.run(
                [ZSH, str(SCRIPT), *args],
                env=environment, capture_output=True, text=True, check=False,
            )
            calls = log.read_text().splitlines() if log.exists() else []
            return result, calls, Path(environment["REC"])

    def test_invalid_arguments_run_no_recording_commands(self):
        for args in [
            (), ("record", "walk"), ("start",), ("stop", ""),
            ("start", "."), ("start", ".."), ("stop", "../walk"),
            ("start", "folder/walk"), ("start", "walk", "extra"),
        ]:
            with self.subTest(args=args):
                result, calls, _ = self.run_rec(*args)
                self.assertEqual(calls, [])
                self.assertEqual(result.returncode, 2)
                self.assertIn("NAME", result.stderr)

    def test_start_uses_only_the_named_recording_directory(self):
        result, calls, recordings = self.run_rec("start", "page walk")
        self.assertEqual(result.returncode, 0, result.stderr)
        folder = recordings / "page walk"
        self.assertEqual(calls, [
            "rm", "-rf", str(folder), "mkdir", "-p", str(folder / "frames"),
            "xcrun", "simctl", "io", "test-simulator", "recordVideo",
            "--codec=h264", "--force", str(folder / "video.mp4"),
        ])
