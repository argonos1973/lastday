import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "orchestrator"))
from session_performance import webrtc_summary


def stats_line(entries):
    labels = ",".join(f'{k}="{v}"' for k, v in entries.items())
    return "webrtc_statistics_info{" + labels + "} 1"


def fixture(nominated=True, traffic=True, relay=False, selected=True):
    entries = {
        "codec.mimeType": "video/AV1",
        "inbound-rtp.kind": "video",
        "inbound-rtp.bytesReceived": "19579936",
        "inbound-rtp.packetsReceived": "16894",
        "inbound-rtp.packetsLost": "9",
        "inbound-rtp.framesReceived": "1148",
        "inbound-rtp.framesDecoded": "1149",
        "inbound-rtp.framesDropped": "0",
        "inbound-rtp.framesPerSecond": "31",
        "inbound-rtp.jitter": "0.002",
        "inbound-rtp-Ia1.kind": "audio",
        "inbound-rtp-Ia1.packetsLost": "40",
        "inbound-rtp-Ia1.jitter": "0.010",
        "candidate-pair.id": "CP1",
        "candidate-pair.nominated": "True" if nominated else "False",
        "candidate-pair.state": "succeeded",
        "candidate-pair.currentRoundTripTime": "0.033",
        "candidate-pair.totalRoundTripTime": "0.5",
        "candidate-pair.responsesReceived": "20",
        "candidate-pair.bytesReceived": "19000000" if traffic else "0",
        "candidate-pair.localCandidateId": "LC1",
        "candidate-pair.remoteCandidateId": "RC1",
        "candidate-pair-CPx_y.id": "CPx_y",
        "candidate-pair-CPx_y.nominated": "False",
        "candidate-pair-CPx_y.state": "succeeded",
        "candidate-pair-CPx_y.currentRoundTripTime": "0.041",
        "candidate-pair-CPx_y.bytesReceived": "0",
        # The first flattened object of each type is unsuffixed and is often
        # not the selected candidate; lookup must use each object's own id.
        "local-candidate.id": "LCother",
        "local-candidate.candidateType": "relay",
        "local-candidate.protocol": "tcp",
        "local-candidate-LC1.id": "LC1",
        "local-candidate-LC1.candidateType": "relay" if relay else "host",
        "local-candidate-LC1.protocol": "tcp" if relay else "udp",
        "remote-candidate.id": "RCother",
        "remote-candidate.candidateType": "relay",
        "remote-candidate.protocol": "tcp",
        "remote-candidate-RC1.id": "RC1",
        "remote-candidate-RC1.candidateType": "srflx",
        "remote-candidate-RC1.protocol": "udp",
    }
    if relay:
        entries["local-candidate-LC1.relayProtocol"] = "tcp"
    if selected:
        entries["transport.selectedCandidatePairId"] = "CP1"
    return stats_line(entries)


class WebRtcSummary(unittest.TestCase):
    def test_full_report(self):
        out = webrtc_summary(["fps 31.0", fixture()])
        self.assertEqual(out["webrtc_codec"], "AV1")
        self.assertEqual(out["webrtc_video_bytes"], 19579936)
        # The video stream is picked over audio even though audio lost more.
        self.assertEqual(out["webrtc_packets_lost"], 9)
        self.assertEqual(out["webrtc_packet_loss_percent"], round(100 * 9 / (16894 + 9), 2))
        self.assertEqual(out["webrtc_jitter_ms"], 2.0)
        self.assertEqual(out["webrtc_frames_decoded"], 1149)
        self.assertEqual(out["webrtc_rtt_ms_last"], 33.0)
        self.assertEqual(out["webrtc_rtt_ms_mean"], round(1000 * 0.5 / 20, 1))
        self.assertEqual(out["webrtc_local_candidate_type"], "host")
        self.assertEqual(out["webrtc_remote_candidate_type"], "srflx")
        self.assertEqual(out["webrtc_local_protocol"], "udp")
        self.assertEqual(out["webrtc_remote_protocol"], "udp")
        self.assertEqual(out["webrtc_media_path"], "udp-direct")

    def test_turn_relay_report_identifies_relay_protocol(self):
        out = webrtc_summary([fixture(relay=True)])
        self.assertEqual(out["webrtc_local_candidate_type"], "relay")
        self.assertEqual(out["webrtc_remote_candidate_type"], "srflx")
        self.assertEqual(out["webrtc_media_path"], "turn-tcp")

    def test_post_disconnect_report_loses_nomination(self):
        out = webrtc_summary([fixture(nominated=False, traffic=False, selected=False)])
        # Stream counters survive; the round trip falls back to any working pair.
        self.assertEqual(out["webrtc_codec"], "AV1")
        self.assertEqual(out["webrtc_rtt_ms_last"], 41.0)
        self.assertNotIn("webrtc_media_path", out)

    def test_websocket_session_has_no_summary(self):
        self.assertEqual(webrtc_summary(["fps 31.0", "latency 7.0"]), {})
        self.assertEqual(webrtc_summary([]), {})
        self.assertEqual(webrtc_summary(["webrtc_statistics_info 1"]), {})

    def test_malformed_values_are_dropped(self):
        out = webrtc_summary([stats_line({
            "codec.mimeType": "video/H264",
            "inbound-rtp.kind": "video",
            "inbound-rtp.bytesReceived": "not-a-number",
            "inbound-rtp.packetsLost": "-4",
            "inbound-rtp.jitter": "nan",
        })])
        self.assertEqual(out, {"webrtc_codec": "H264"})


if __name__ == "__main__":
    unittest.main()
