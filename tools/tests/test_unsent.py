"""Run the unsent records' rules on macOS: the app has no test target."""
from pathlib import Path
import shutil
import subprocess
import sys
import unittest


SOURCES = Path(__file__).resolve().parents[2] / "Sources"


@unittest.skipUnless(sys.platform == "darwin" and shutil.which("swift"), "requires Swift on macOS")
class UnsentTests(unittest.TestCase):
    def test_unsent(self):
        # Foundation only: never the browser, its store or CloudKit.
        rules = (SOURCES / "Unsent.swift").read_text()
        tests = Path(__file__).with_name("UnsentTests.swift").read_text()
        subprocess.run(["swift", "-"], input=f"{rules}\n{tests}", text=True, check=True)


if __name__ == "__main__":
    unittest.main()
