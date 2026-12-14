import hashlib
import io
import os
import sys
import time
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "bin"))
import activate_cloud_client as release
import prune_cloud_clients as retention


class Activation(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name).resolve()
        self.live = self.root / "game"
        self.stage = self.root / "game-next-01234567"
        for d in (self.live, self.stage):
            (d / "native/bin").mkdir(parents=True)
            for name in release.FILES:
                (d / name).write_bytes(d.name.encode())
            (d / release.CLIENT).chmod(0o755)
        self.hashes = (hashlib.sha256(self.stage.name.encode()).hexdigest(),) * 4
        self.enterContext(patch.object(release.urllib.request, "urlopen",
                                      return_value=io.BytesIO(b'{"sessions_active":0,"queue":0}')))

    def activate(self):
        release.activate(self.root, "01234567", self.hashes)

    def test_validated_exchange_leaves_only_live_release(self):
        if not sys.platform.startswith("linux"):
            self.skipTest("Requires Linux renameat2")
        with patch.object(release, "mounted_clients", return_value=(set(), set())):
            self.activate()
        self.assertEqual((self.live / release.CLIENT).read_text(), self.stage.name)
        self.assertEqual({p.name for p in self.root.iterdir()}, {"game", ".release.lock"})

    def test_refuses_extra_data_and_bad_hash(self):
        unknown = self.live / "savegame.json"
        unknown.touch()
        with self.assertRaisesRegex(ValueError, "contents"):
            self.activate()
        unknown.unlink()
        (self.stage / release.CLIENT).write_bytes(b"incomplete")
        with self.assertRaisesRegex(ValueError, "SHA256"):
            self.activate()
        self.assertEqual((self.live / release.CLIENT).read_text(), "game")

    def test_racing_session_keeps_mounted_executable(self):
        if not sys.platform.startswith("linux"):
            self.skipTest("Requires Linux renameat2")
        old = release.inode(self.live / release.CLIENT)
        with patch.object(release, "mounted_clients", side_effect=[(set(), set()), ({old}, set())]):
            with self.assertRaisesRegex(RuntimeError, "pins"):
                self.activate()
        self.assertEqual((self.stage / release.CLIENT).read_text(), "game")

        # The original mount path might now point to the live directory.
        marker = self.root / ".displaced-01234567"
        with patch.object(retention, "mounted_clients", return_value=({old}, {self.live})):
            retention.prune(self.root, True)
            self.assertTrue(marker.exists() and self.stage.exists())
        with patch.object(retention, "mounted_clients", return_value=(set(), set())):
            retention.prune(self.root)
            self.assertTrue(marker.exists() and self.stage.exists())
            retention.prune(self.root, True)
        self.assertFalse(marker.exists() or self.stage.exists())
        self.assertEqual((self.live / release.CLIENT).read_bytes(), self.stage.name.encode())

    def test_candidate_untouched_if_exchange_interrupted(self):
        marker = self.root / ".displaced-01234567"
        marker.write_text(retention.release_key(self.live))
        with patch.object(retention, "mounted_clients", return_value=(set(), set())):
            retention.prune(self.root, True)
        self.assertFalse(marker.exists())
        retention.check_layout(self.stage)
        retention.check_layout(self.live)

    def test_reused_staging_path_and_missing_marker(self):
        with patch.object(retention, "mounted_clients", return_value=(set(), set())):
            retention.prune(self.root, True)
            retention.check_layout(self.stage)
            marker = self.root / ".displaced-01234567"
            marker.write_text(retention.release_key(self.stage))
            (self.stage / release.CLIENT).write_bytes(b"new upload in place")
            retention.prune(self.root, True)
            self.assertEqual((self.stage / release.CLIENT).read_bytes(), b"new upload in place")
            retention.check_layout(self.live)

    def test_qa_cleanup_protects_active_recent_mounted_and_unrelated_files(self):
        qa = self.root / "qa-tirones-lan"
        def make(rel):
            path = qa / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"sample")
            return path
        stale = make("bake-a1234567/forest-litter.cache")
        pipeline = ".local/share/godot/app_userdata/Un dia mas/vulkan/pipelines.mobile.gpu.cache"
        mesa = ".cache/mesa_shader_cache/dd/" + "a"*62
        old = make("wire-12345678/client/home/" + pipeline)
        gpu = make("wire-12345678/server/home/" + mesa)
        current = make("bake-01234567/forest-litter.cache")
        pinned = make("stream-87654321/home/" + mesa)
        report = make("bake-a1234567/stats.json")
        custom = make("wire-12345678/client/home/" + pipeline.replace("pipelines.mobile.gpu.cache", "settings.json"))
        other = make("personal/home/" + pipeline)
        profile = self.root / "state/homes/user"
        profile.mkdir(parents=True)
        outside = profile / pipeline
        outside.parent.mkdir(parents=True)
        outside.write_bytes(b"player")
        link = qa / "stream-11111111/home"
        link.parent.mkdir()
        link.symlink_to(profile, target_is_directory=True)
        cutoff = time.time() + 60
        os.utime(self.live / release.CLIENT, (cutoff, cutoff))
        recent = make("bake-22222222/forest-litter.cache")
        os.utime(recent, (cutoff + 60, cutoff + 60))
        args = (self.root, "01234567", {qa / "stream-87654321/home"})
        self.assertEqual(retention.prune_qa_caches(*args), 18)
        self.assertTrue(stale.exists() and old.exists() and gpu.exists())
        self.assertEqual(retention.prune_qa_caches(*args, apply=True), 18)
        self.assertFalse(stale.exists() or old.exists() or gpu.parent.exists())
        for path in (current, pinned, report, custom, other, outside, recent, self.live / release.CLIENT):
            self.assertTrue(path.is_file(), path)
        self.assertEqual(retention.prune_qa_caches(*args, apply=True), 0)

    def test_qa_io_failure_does_not_invalidate_activation(self):
        if not sys.platform.startswith("linux"):
            self.skipTest("Requires Linux renameat2")
        with patch.object(release, "mounted_clients", return_value=(set(), set())), \
                patch.object(retention, "prune_qa_caches", side_effect=PermissionError()):
            self.activate()
        self.assertFalse(self.stage.exists())
        retention.check_layout(self.live)

    def test_complete_archive_removed_but_unmarked_upload_untouched(self):
        old = self.root / "game-retained-before-abcdef01"
        (old / "native/bin").mkdir(parents=True)
        for name in release.FILES:
            (old / name).write_bytes(b"old")
        (old / release.CLIENT).chmod(0o755)
        with patch.object(retention, "mounted_clients", return_value=(set(), {old / "native"})):
            retention.prune(self.root, True)
            retention.check_layout(old)
        with patch.object(retention, "mounted_clients", return_value=(set(), set())):
            retention.prune(self.root, True)
        self.assertFalse(old.exists())
        retention.check_layout(self.stage)
        retention.check_layout(self.live)

    def test_docker_query_failure_after_exchange_recovers(self):
        if not sys.platform.startswith("linux"):
            self.skipTest("Requires Linux renameat2")
        with patch.object(release, "mounted_clients", side_effect=[(set(), set()), OSError()]):
            with self.assertRaises(OSError):
                self.activate()
        retention.check_layout(self.stage)
        with patch.object(retention, "mounted_clients", return_value=(set(), set())):
            retention.prune(self.root, True)
        self.assertFalse(self.stage.exists())
        self.assertEqual((self.live / release.CLIENT).read_bytes(), self.stage.name.encode())
