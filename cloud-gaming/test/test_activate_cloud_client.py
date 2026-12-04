import hashlib
import io
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "bin"))
import activate_cloud_client as release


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
