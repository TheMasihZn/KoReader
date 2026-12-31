# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""Test: python3 -m unittest tools/corridor/test_threadsToGit.py"""
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import threadsToGit  # noqa: E402


class ThreadsToGitTests(unittest.TestCase):
    def test_branchesAndMergesBecomeGit(self):
        events = [
            {"kind": "step", "thread": "main", "title": "start", "content": "User: begin"},
            {"kind": "branch", "thread": "idea", "parent": "main"},
            {"kind": "step", "thread": "idea", "title": "explore", "content": "User: what if"},
            {"kind": "step", "thread": "main", "title": "go on"},
            {"kind": "merge", "thread": "idea", "parent": "main", "title": "found it"},
        ]
        with tempfile.TemporaryDirectory() as folder:
            repo = threadsToGit.build(events, Path(folder) / "thoughts")
            log = subprocess.run(["git", "-C", str(repo), "log", "--format=%s %p", "main"],
                                 capture_output=True, text=True).stdout.splitlines()
            self.assertTrue(log[0].startswith("idea merges back into main: found it"))
            self.assertEqual(len(log[0].split()) - len("idea merges back into main: found it".split()), 2)  # two parents
            self.assertTrue((repo / "2.explore.thought").exists())
            self.assertEqual((repo / "2.explore.thought").read_text(), "User: what if")


if __name__ == "__main__":
    unittest.main()
