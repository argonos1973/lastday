"""Check retirement against pinned directory mounts, not just their original host paths."""
import importlib.util
import io
import json
import os
import subprocess
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("retention", Path(__file__).resolve().parents[1] / "bin/prune_cloud_clients.py")
retention = importlib.util.module_from_spec(spec)
spec.loader.exec_module(retention)


class ClientRetention(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name).resolve()
        self.live = self.binary("game")
        self.mounted = self.binary("game-retained-before-aaaabbbb")
        self.old = self.binary("game-retained-before-1234abcd")

    def binary(self, folder):
        path = self.root / folder / retention.CLIENT
        path.parent.mkdir(parents=True)
        path.write_bytes(b"fixture")
        path.chmod(0o755)
        return path

    def test_directory_exchange_preserves_the_mounted_inode_until_disconnect(self):
        home = self.binary("state/homes/1234abcd")
        library = self.old.with_name("liblastday_nav.so")
        library.touch()
        (self.root / "game-retained-before-1234beef").symlink_to(home.parent)
        alias = self.root / "game-retained-before-cafecafe" / retention.CLIENT
        alias.parent.mkdir()
        os.link(self.live, alias)
        mount = {"Type": "bind", "Source": str(self.live.parent), "Destination": "/opt/lastday"}
        docker = ["abc", json.dumps([{"Mounts": [mount], "State": {"Status": "running"}, "Id": "abc"}]),
                  retention.inode(self.mounted)]
        with patch.object(subprocess, "check_output", side_effect=docker + docker), redirect_stdout(io.StringIO()) as out:
            retention.prune(self.root)
            self.assertTrue(self.old.exists())
            retention.prune(self.root, True)
            self.assertIn(f"Would remove: {self.old}", out.getvalue())
        self.assertFalse(self.old.exists())
        self.assertTrue(all(f.exists() for f in (self.mounted, self.live, library, home, alias)))
        with patch.object(subprocess, "check_output", return_value=""), redirect_stdout(io.StringIO()):
            retention.prune(self.root, True)
        self.assertFalse(self.mounted.exists())
        self.assertTrue(all(f.exists() for f in (self.live, library, home, alias)))

    def test_docker_failure_leaves_all_binaries_in_place(self):
        with patch.object(subprocess, "check_output", side_effect=subprocess.TimeoutExpired("docker", 15)):
            with self.assertRaises(subprocess.TimeoutExpired):
                retention.prune(self.root, True)
        self.assertTrue(all(f.exists() for f in (self.old, self.mounted, self.live)))


if __name__ == "__main__":
    unittest.main()
