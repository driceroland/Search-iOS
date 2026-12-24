"""Run the shared merge with the iPhone's bookmark model and JSON codec on macOS."""
from pathlib import Path
import shutil
import subprocess
import sys
import unittest


SOURCES = Path(__file__).resolve().parents[2] / "Sources"


@unittest.skipUnless(sys.platform == "darwin" and shutil.which("swift"), "requires Swift on macOS")
class BookmarkSyncTests(unittest.TestCase):
    def test_bookmark_sync(self):
        # The app has no test target. Compile only the Foundation code, so
        # these tests never instantiate the browser, its store or CloudKit.
        sync = (SOURCES / "Sync.swift").read_text()
        model = sync[sync.index("struct Bookmark:"):sync.index("struct SpaceInfo:")]
        codec = sync[sync.index("nonisolated static let recordBudget"):sync.index("static func record(_ key:")]
        merge = (SOURCES / "BookmarkSync.swift").read_text()
        tests = Path(__file__).with_name("BookmarkSyncTests.swift").read_text()
        subprocess.run(
            ["swift", "-"],
            input=f"{merge}\n{model}\n@MainActor enum ICloudMerge {{\n{codec}\n}}\n{tests}",
            text=True, check=True,
        )


if __name__ == "__main__":
    unittest.main()
