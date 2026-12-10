import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "orchestrator"))
from turn_relay import transport_args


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
