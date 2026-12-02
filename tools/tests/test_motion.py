"""Regression tests for the recording motion checker (requires Pillow).

Run with: python3 -m unittest discover -s tools/tests
"""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from PIL import Image


SCRIPT = Path(__file__).resolve().parents[1] / "motion.py"


class MotionTests(unittest.TestCase):
    def check_recording(self, count, changed_frame):
        # Keep generated recordings inside the checkout and remove them afterward.
        with tempfile.TemporaryDirectory(dir=SCRIPT.parent) as root:
            frames = Path(root) / "frames"
            frames.mkdir()
            for number in range(1, count + 1):
                colour = 255 if number == changed_frame else 0
                with Image.new("L", (1, 1), colour) as frame:
                    frame.save(frames / f"{number:03d}.png")
            result = subprocess.run(
                [sys.executable, "-B", str(SCRIPT), root],
                capture_output=True, text=True, check=True,
            )
            return result.stdout

    def test_transition_at_frame_1000_stays_in_recording_order(self):
        output = self.check_recording(1001, 1000)
        self.assertEqual(
            output,
            "frames 1000-1001: 2 moving, peak 255.0 at 1000\n",
        )

    def test_short_recording_keeps_its_frame_numbers(self):
        output = self.check_recording(4, 3)
        self.assertEqual(output, "frames 3-4: 2 moving, peak 255.0 at 3\n")


if __name__ == "__main__":
    unittest.main()
