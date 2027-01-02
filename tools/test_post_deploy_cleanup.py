"""Exercise the workstation cleanup on disposable releases, never on real builds."""
import hashlib
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tools import post_deploy_cleanup as cleanup


class ReleaseCleanup(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory())).resolve()
        self.tmp = self.root / "build/tmp"
        self.release = self.tmp / "entrega-new"
        self.old = self.tmp / "entrega-old"
        self.qa = self.tmp / "qa-run"
        tip, parent = "a" * 40, "b" * 40
        live = {"version": tip[:8]}
        prior = {"version": parent[:8]}
        packages = {"version": tip[:8], "revision": tip}
        for role, name in cleanup.BINARIES.items():
            for base, data in ((self.release, role), (self.release / "linux-local", role),
                               (self.old, "old_" + role), (self.release / "prev", "old_" + role)):
                self.write(base / role / name, data)
                live[data] = hashlib.sha256(data.encode()).hexdigest()
            prior[role] = live["old_" + role]
            packages[role] = {"sha256": live[role]}
        self.copy = self.release / "linux-local/client/LastDay.x86_64"
        self.original = self.release / "client/LastDay.x86_64"
        home = self.qa / "run/Library/Application Support/Godot/app_userdata/Un dia mas"
        self.cache = self.write(home / "vulkan/pipelines.mobile.test.cache", "shader")
        self.save = self.write(home / "saves/server_savegame.json", "player")
        self.write(self.qa / "validation-rev", parent)
        self.write(self.qa / "code.sha256", hashlib.sha256(b"patch").hexdigest())
        self.write(self.root / "version.txt", tip[:8])
        self.write(self.release / "packages.json", packages)
        self.write(self.old / "activated.json", prior)
        self.write(self.release / "activated.json", live)
        self.write(self.release / "world-live.json",
                   {"revision": tip[:8], "unit": {"ActiveState": "active"}, "errors": 0})
        self.write(self.release / "http-live.json", {"rev": tip[:8], "websocket": {"status": 101}})
        self.write(self.release / "browser-live.json", {"rev": tip[:8], "checks": ["ok"]})
        self.verify = self.write(self.release / "verify-live.log", "DONE verify " + tip[:8])
        def git(root, op, *args):
            if op == "rev-parse":
                return parent if args[-1].endswith("^") else tip
            return ""

        self.enterContext(patch.object(cleanup, "git", side_effect=git))
        self.opened = b""
        self.enterContext(patch.object(cleanup.subprocess, "check_output",
                                      side_effect=lambda cmd: self.opened if cmd[0] == "lsof" else b"patch"))

    @staticmethod
    def write(path, value):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(value) if isinstance(value, dict) else value)
        return path

    def clean(self, apply=True):
        return cleanup.clean(self.root, self.release.name, self.old.name, [self.qa.name], apply)

    def test_only_staging_files_and_scoped_caches_are_retired(self):
        other = self.write(self.tmp / "other" / self.cache.relative_to(self.qa), "unrelated")
        self.assertEqual(self.clean(False)["files"], 5)
        self.assertTrue(self.copy.exists())
        self.clean()
        self.assertFalse(self.copy.exists())
        self.assertFalse(self.cache.exists())
        self.assertEqual(self.original.read_text(), "client")
        self.assertEqual((self.old / "server/LastDayServer.x86_64").read_text(), "old_server")
        self.assertEqual(self.save.read_text(), "player")
        self.assertEqual(other.read_text(), "unrelated")
        self.assertEqual(self.clean()["files"], 0)

    def test_missing_evidence_or_wrong_rollback_blocks_entire_batch(self):
        self.verify.write_text("verification failed")
        with self.assertRaises(ValueError):
            self.clean()
        self.verify.write_text("DONE verify aaaaaaaa")
        (self.old / "server/LastDayServer.x86_64").write_text("different")
        with self.assertRaises(ValueError):
            self.clean()
        self.assertTrue(self.copy.exists() and self.cache.exists())

    def test_private_build_must_belong_to_this_patch(self):
        path = self.write(self.qa / "linux-local/client/LastDay.x86_64", "private")
        manifest = {"private_only": True, "base": "c" * 40,
                    "client": {"sha256": hashlib.sha256(path.read_bytes()).hexdigest()}}
        self.write(self.qa / "packages.json", manifest)
        (self.release / "activated.json").touch()
        with self.assertRaises(ValueError):
            self.clean()
        self.assertTrue(path.exists() and self.copy.exists())
        manifest["base"] = "b" * 40
        self.write(self.qa / "packages.json", manifest)
        self.clean()
        self.assertFalse(path.exists())
        self.assertTrue(self.original.exists())

    def test_open_file_and_shared_inode_block_deletion(self):
        self.opened = os.fsencode(f"n{self.cache}\n")
        with self.assertRaises(ValueError):
            self.clean()
        self.opened = b""
        os.link(self.copy, self.root / "export")
        with self.assertRaises(ValueError):
            self.clean()
        self.assertTrue(self.copy.exists() and self.cache.exists())

    def test_no_symlink_or_worktree_traversal(self):
        outside = self.root / "elsewhere"
        self.qa.rename(outside)
        self.qa.symlink_to(outside, target_is_directory=True)
        with self.assertRaises(ValueError):
            self.clean()
        self.write(self.release / "linux-local/.git", "gitdir: another location")
        with self.assertRaises(ValueError):
            cleanup.clean(self.root, self.release.name, self.old.name, [], True)
        self.assertTrue(self.copy.exists() and self.cache.exists())
