import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "orchestrator"))
from turn_relay import _lan_ice_args, transport_args


class TurnRelay(unittest.TestCase):
    def test_optional_relay_and_failure_fallback(self):
        with tempfile.TemporaryDirectory() as tmp, patch("turn_relay.urlopen") as fetch:
            home = Path(tmp)
            (home / ".config").mkdir()
            ws = transport_args("", home)
            fetch.assert_not_called()
            key = home / "fixture-key"
            key.write_text('{"uid":"fixture","secret":"permanent-fixture"}')
            fetch.side_effect = TimeoutError()
            self.assertEqual(transport_args(key, home), ws)
            fetch.side_effect = None
            server = {"urls": ["turn:example.invalid:3478?transport=udp"],
                      "username": "temporary", "credential": "short-lived"}
            fetch.return_value = io.BytesIO(json.dumps({"iceServers": server}).encode())
            args = transport_args(key, home)
            self.assertIn("SELKIES_MODE=webrtc", args)
            self.assertNotIn("permanent-fixture", str(args))
            cfg = home / ".config/turn-ice.json"
            self.assertEqual(json.loads(cfg.read_text()), {"iceServers": [server]})
            self.assertEqual(cfg.stat().st_mode & 0o777, 0o600)

    def test_lan_candidate_matches_the_published_session_udp_port(self):
        with tempfile.TemporaryDirectory() as tmp, patch("turn_relay.urlopen") as fetch:
            home = Path(tmp)
            (home / ".config").mkdir()
            key = home / "fixture-key"
            key.write_text('{"uid":"fixture","secret":"permanent-fixture"}')
            server = {"urls": ["turn:example.invalid:3478?transport=udp"],
                      "username": "temporary", "credential": "short-lived"}
            fetch.return_value = io.BytesIO(json.dumps({"iceServers": [server]}).encode())
            args = transport_args(key, home, "https://192.168.1.52:8443", 18100)
            self.assertIn("192.168.1.52:18100:18100/udp", args)
            self.assertIn("SELKIES_WEBRTC_PUBLIC_IP=192.168.1.52", args)
            self.assertIn("SELKIES_WEBRTC_UDP_MUX_PORT=18100", args)
            self.assertIn("SELKIES_WEBRTC_ICE_LITE=false", args)
            self.assertIn("SELKIES_ENABLE_DUAL_MODE=true", args)
            self.assertNotIn("permanent-fixture", str(args))
            other = _lan_ice_args("https://192.168.1.52:8443", 18101)
            self.assertIn("192.168.1.52:18101:18101/udp", other)

    def test_unconfigured_lan_does_not_publish_a_wildcard_or_public_port(self):
        for url in ("", "https://cloud.example", "https://203.0.113.2", "https://0.0.0.0",
                    "https://127.0.0.1", "https://[::1]", "https://169.254.1.2", "https://[invalid"):
            with self.subTest(url=url):
                self.assertEqual(_lan_ice_args(url, 18100), [])
        for port in (0, 1023, 65536):
            self.assertEqual(_lan_ice_args("https://192.168.1.52", port), [])
        with tempfile.TemporaryDirectory() as tmp, patch("turn_relay.urlopen") as fetch:
            self.assertNotIn("-p", transport_args("", Path(tmp), "https://192.168.1.52", 18100))
            fetch.assert_not_called()
