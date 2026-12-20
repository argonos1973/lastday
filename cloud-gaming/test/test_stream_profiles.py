"""Exercise the real container builder without starting Docker or contacting TURN."""
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1] / "orchestrator"


def load_cloud(state, experimental):
    spec = importlib.util.spec_from_file_location("profiles_cloud", ROOT / "cloud_orchestrator.py")
    cloud = importlib.util.module_from_spec(spec)
    with patch.object(sys, "path", [str(ROOT), *sys.path]), patch.dict(os.environ, {
        "LD_CLOUD_STATE_DIR": state, "LD_CLOUD_EXPERIMENTAL_PROFILES": experimental,
        "LD_CLOUD_TURN_KEY_FILE": "",
    }):
        spec.loader.exec_module(cloud)
    return cloud


class StreamProfiles(unittest.TestCase):
    def test_advertised_caps_reach_both_processes(self):
        with tempfile.TemporaryDirectory() as state:
            disabled = load_cloud(state, "false")
            self.assertNotIn("fluido45", disabled.PROFILES)
            self.assertNotIn("fluido60", disabled.PROFILES)
            cloud = load_cloud(state, "true")
            for i, (name, fps) in enumerate((("bajo", 30), ("fluido45", 45), ("fluido60", 60), ("maximo", 60))):
                slot = dict(id=f"{i:08x}", profile=name, port=18190, container="fixture", created=0, last_activity=0)
                with patch.object(cloud, "transport_args", return_value=["-e", "SELKIES_MODE=websockets"]), \
                     patch.object(cloud, "docker", return_value=subprocess.CompletedProcess([], 0)) as docker:
                    self.assertTrue(cloud.create_container(slot))
                command = docker.call_args.args[0]
                public = cloud.public_session(slot)
                self.assertEqual(public["fps"], fps)
                self.assertEqual(public["transport_offer"], "websockets")
                self.assertNotIn(slot["stream_password"], str(public))
                self.assertIn(f"SELKIES_FRAMERATE={fps}", command)
                self.assertIn(f"LD_CLOUD_FPS={fps}", command)
                self.assertIn(f"DISPLAY_SIZEW={public['width']}", command)
                self.assertIn(f"DISPLAY_SIZEH={public['height']}", command)
