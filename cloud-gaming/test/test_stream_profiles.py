"""Exercise the real container builder without starting Docker or contacting TURN."""
import importlib.util
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1] / "orchestrator"
with patch.object(sys, "path", [str(ROOT), *sys.path]):
    import render_cache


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
    def test_live_profile_flushes_release_logs_without_changing_audio_preferences(self):
        with tempfile.TemporaryDirectory() as state:
            cloud = load_cloud(state, "false")

            def launch(sid, enabled):
                slot = dict(id=sid, profile="bajo", client_id="survivor", port=18190, container="fixture")
                with patch.dict(os.environ, {"LD_CLOUD_CLIENT_PROFILE": enabled}), \
                     patch.object(cloud, "docker", return_value=subprocess.CompletedProcess([], 0)):
                    self.assertTrue(cloud.create_container(slot))
                return cloud.STATE / "homes" / sid / render_cache.USERDATA / "audio_device_override.cfg"

            self.assertIn("run/flush_stdout_on_print=true", launch("00000001", "1").read_text())
            config = launch("00000002", "0")
            self.assertFalse(config.exists())
            audio = "[audio]\ndriver/enable_input=false\n"
            config.write_text(audio)
            self.assertEqual(launch("00000002", "1").read_text(), audio)

    def test_encoder_preference_allows_fallback_but_respects_operator_pins(self):
        for env, local, prefer, expected in (("", {}, False, "av1enc,h264enc"),
                                             ("", {}, True, "h264enc,av1enc"),
                                             ("h264enc", {}, False, "h264enc"),
                                             ("h264enc", {"encoder": "av1enc"}, True, "av1enc")):
            with self.subTest(expected=expected), tempfile.TemporaryDirectory() as state, \
                 patch.dict(os.environ, {"LD_CLOUD_ENCODER": env}):
                cloud = load_cloud(state, "false")
                cloud.LOCAL_CONFIG.update(local)
                slot = dict(id="00000001", profile="bajo", port=18190, container="fixture", prefer_h264=prefer)
                with patch.object(cloud, "transport_args", return_value=["-e", "SELKIES_MODE=webrtc"]), \
                     patch.object(cloud, "docker", return_value=subprocess.CompletedProcess([], 0)) as docker:
                    self.assertTrue(cloud.create_container(slot))
                encoders = [arg for arg in docker.call_args.args[0] if arg.startswith("SELKIES_ENCODER=")]
                self.assertEqual(encoders, ["SELKIES_ENCODER=" + expected])

    def test_only_multislot_hosts_request_a_shared_graphics_budget(self):
        with tempfile.TemporaryDirectory() as state:
            cloud = load_cloud(state, "false")
            cloud.RENDER_IDLE_SECONDS = 0
            for enabled, slots in ((True, 1), (False, 2), (True, 2)):
                cloud.SHARE_GPU = enabled
                cloud.MAX_SESSIONS = slots
                slot = dict(id="00000001", profile="bajo", port=18190, container="fixture")
                with patch.object(cloud, "docker", return_value=subprocess.CompletedProcess([], 0)) as docker:
                    self.assertTrue(cloud.create_container(slot))
                command = docker.call_args.args[0]
                self.assertEqual("LD_CLOUD_SHARED_FILE=/home/ubuntu/.cloud-gpu-shared" in command, enabled and slots == 2)
                self.assertFalse(any(arg.startswith("LD_CLOUD_IDLE_FILE=") for arg in command))

    def test_a_cold_slot_receives_only_matching_private_render_caches(self):
        with tempfile.TemporaryDirectory() as state:
            cloud = load_cloud(state, "false")
            base = Path(state).resolve()
            game = base / "game"
            game.mkdir()
            (game / "LastDay.x86_64").write_bytes(b"candidate")
            seed = base / "offline.zip"
            data = base / "offline" / render_cache.USERDATA
            name = Path("shader_cache/TestShaderRD") / ("1" * 64) / ("a" * 40 + ".vulkan.cache")
            (data / name).parent.mkdir(parents=True)
            (data / name).write_bytes(b"shader")
            (data / "client_id.txt").write_text("not a player")
            (data / "vulkan").mkdir()
            (data / "vulkan/pipelines.mobile.gpu.cache").symlink_to(data / "client_id.txt")
            render_cache.bake_render_cache(base / "offline", seed, render_cache.render_key(game, "mtl"))
            cloud.GAME_DIR = game
            cloud.LOCAL_CONFIG["render_cache"] = str(seed)

            def launch(sid, image):
                slot = dict(id=sid, profile="bajo", port=18190, container="test", client_id="survivor")
                with patch.object(cloud, "docker", return_value=subprocess.CompletedProcess([], 0, image, "")):
                    self.assertTrue(cloud.create_container(slot))
                return base / "homes" / sid / render_cache.USERDATA

            a = launch("00000001", "mtl")
            self.assertEqual((a / "client_id.txt").read_text(), "survivor")
            self.assertFalse((a / "vulkan").exists())
            self.assertEqual((a / name).read_bytes(), b"shader")
            (a / name).write_bytes(b"session A")
            self.assertEqual((launch("00000002", "mtl") / name).read_bytes(), b"shader")
            self.assertFalse((launch("00000003", "other") / name).exists())
            (game / "LastDay.x86_64").write_bytes(b"new release")
            self.assertFalse((launch("00000004", "mtl") / name).exists())
            seed.write_bytes(b"incomplete")
            self.assertFalse((launch("00000005", "mtl") / name).exists())

    def test_vulkan_uses_the_declared_payload_not_the_allocation_size(self):
        with tempfile.TemporaryDirectory() as state:
            base = Path(state).resolve()
            name = render_cache.USERDATA / "vulkan/pipelines.mobile.intel.cache"
            original = base / "offline" / name
            original.parent.mkdir(parents=True)
            payload = bytes(range(64))
            # Godot 4.7 x86-64 header, including the driver's actual byte count.
            data = struct.pack("<IIQIII16sB3x", 869, len(payload), 123, 32902, 32069, 1, b"mtl", 8) + payload
            for case, source in (("exact", data), ("padded", data + b"unused"), ("short", data[:-1])):
                with self.subTest(case=case):
                    original.write_bytes(source)
                    seed = base / (case + ".zip")
                    render_cache.bake_render_cache(base / "offline", seed, b"mtl")
                    home = base / case
                    self.assertEqual(render_cache.seed_render_cache(home, seed, b"mtl"), case != "short")
                    self.assertEqual(original.read_bytes(), source)
                    if case == "short":
                        self.assertFalse((home / name).exists())
                    else:
                        self.assertEqual((home / name).read_bytes(), data)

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
