import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "orchestrator"))
from turn_relay import (_lan_ice_args, public_network, public_signal, requires_relay,
                        server_public_network, transport_args)


class PublicSignalling(unittest.TestCase):
    def test_egress_hint_is_separate_from_turn_credentials_and_optional(self):
        with patch("turn_relay.urlopen") as fetch:
            fetch.return_value = io.BytesIO(b"fl=test\nip=1.1.1.1\nhttp=http/1.1\n")
            self.assertEqual(server_public_network(), public_network("1.1.1.1"))
            self.assertNotIn("Authorization", fetch.call_args.args[0].headers)
            self.assertIsNone(fetch.call_args.args[0].data)
            fetch.side_effect = TimeoutError()
            self.assertIsNone(server_public_network())
            self.assertTrue(requires_relay("1.1.1.1", None))

    def test_direct_ipv6_requires_different_networks_and_a_public_viewer(self):
        server = public_network("2606:4700:4700::1")
        for viewer in ("2606:4700:4700::2", "192.168.1.15", "::1", None):
            with self.subTest(viewer=viewer):
                self.assertTrue(requires_relay(viewer, server))
        self.assertFalse(requires_relay("2001:4860:4860::8888", server))

    def test_public_answer_also_removes_private_candidates_and_related_addresses(self):
        for control in ("HELLO 1 {}", "SESSION server", "SESSION_OK peer", 'peer {"ice":{"candidate":""}}'):
            self.assertEqual(public_signal(control), control)
        private = ["10.0.0.2", "fe80::1", "::ffff:192.168.1.52", "device.local", "100.64.0.1"]
        lines = [f"a=candidate:1 1 udp 100 {ip} 18100 typ host" for ip in private]
        lines += ["a=remote-candidates:1 10.0.0.2 18100",
                  "a=candidate:2 1 udp 80 8.8.4.4 4321 typ relay raddr fe80::1 rport 18100",
                  "a=end-of-candidates"]
        message = "server " + json.dumps({"sdp": {"type": "answer", "sdp": "\r\n".join(lines) + "\r\n"}})
        result = public_signal(message)
        self.assertIn("8.8.4.4 4321 typ relay", result)
        self.assertIn("a=end-of-candidates", result)
        for ip in private:
            self.assertNotIn(ip, result)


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
        for url in ("", "http://192.168.1.52", "https://user@192.168.1.52", "https://192.168.1.52:bad",
                    "https://192.168.1.52:", "https://192.168.1.52:0", "https://192.168.1.52/p/identity",
                    "https://cloud.example", "https://203.0.113.2", "https://0.0.0.0",
                    "https://127.0.0.1", "https://[::1]", "https://169.254.1.2", "https://[invalid"):
            with self.subTest(url=url):
                self.assertEqual(_lan_ice_args(url, 18100), [])
        for port in (0, 1023, 65536):
            self.assertEqual(_lan_ice_args("https://192.168.1.52", port), [])
        with tempfile.TemporaryDirectory() as tmp, patch("turn_relay.urlopen") as fetch:
            self.assertNotIn("-p", transport_args("", Path(tmp), "https://192.168.1.52", 18100))
            fetch.assert_not_called()
