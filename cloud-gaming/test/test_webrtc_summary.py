import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "orchestrator"))
from session_performance import summarize_video, webrtc_summary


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
    def test_decoder_power_is_reported_only_for_the_video_receiver(self):
        for flag, expected in (("true", True), ("False", False), ("unknown", None)):
            with self.subTest(flag=flag):
                result = webrtc_summary([stats_line({
                    "inbound-rtp.kind": "video", "inbound-rtp.powerEfficientDecoder": flag,
                    "inbound-rtp-a.kind": "audio", "inbound-rtp-a.powerEfficientDecoder": "true",
                })])
                self.assertIs(result.get("webrtc_power_efficient_decoder"), expected)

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
        # The protocol of an ICE candidate need not be the browser's link to TURN.
        line = fixture(relay=True).replace('relayProtocol="tcp"', 'relayProtocol=""')
        self.assertEqual(webrtc_summary([line])["webrtc_media_path"], "turn")

    def test_disconnected_transport_keeps_video_counters_but_not_a_stale_route(self):
        for nominated, traffic in ((False, False), (False, True), (True, True)):
            with self.subTest(nominated=nominated, traffic=traffic):
                out = webrtc_summary([fixture(nominated, traffic, selected=False)])
                self.assertEqual(out["webrtc_frames_decoded"], 1149)
                self.assertEqual(out["webrtc_codec"], "AV1")
                self.assertNotIn("webrtc_rtt_ms_last", out)
                self.assertNotIn("webrtc_rtt_ms_mean", out)
                self.assertNotIn("webrtc_media_path", out)

    def test_missing_video_transport_id_does_not_choose_between_two_paths(self):
        line = fixture().replace('candidate-pair-CPx_y.bytesReceived="0"',
                                 'transport-other.selectedCandidatePairId="CPx_y"')
        out = webrtc_summary([line])
        self.assertNotIn("webrtc_media_path", out)
        self.assertNotIn("webrtc_rtt_ms_last", out)

    def test_only_audio_received_is_not_video_evidence(self):
        out = webrtc_summary([stats_line({
            "codec.mimeType": "video/H264", "inbound-rtp.kind": "audio",
            "transport.selectedCandidatePairId": "audio",
            "candidate-pair-audio.state": "succeeded", "candidate-pair-audio.currentRoundTripTime": "0.051",
        })])
        self.assertEqual(out, {})

    def test_an_unlinked_video_does_not_inherit_the_remaining_audio_transport(self):
        out = webrtc_summary([stats_line({
            "inbound-rtp.kind": "video", "inbound-rtp.framesDecoded": "20",
            "inbound-rtp-a.kind": "audio", "inbound-rtp-a.transportId": "ta",
            "transport-ta.selectedCandidatePairId": "audio",
            "candidate-pair-audio.state": "succeeded", "candidate-pair-audio.currentRoundTripTime": "0.2",
        })])
        self.assertEqual(out, {"webrtc_frames_decoded": 20})

    def test_explicitly_selected_pair_keeps_its_rtt_without_traffic(self):
        out = webrtc_summary([fixture(nominated=False, traffic=False)])
        self.assertEqual(out["webrtc_rtt_ms_last"], 33.0)

    def test_selected_transport_matches_flattened_pair_id(self):
        out = webrtc_summary([stats_line({
            "inbound-rtp.kind": "video",
            "transport.selectedCandidatePairId": "active",
            "candidate-pair-active.state": "succeeded",
            "candidate-pair-active.currentRoundTripTime": "0.032",
            "candidate-pair.state": "succeeded", "candidate-pair.selected": "true",
            "candidate-pair.bytesReceived": "555", "candidate-pair.currentRoundTripTime": "0.085",
        })])
        self.assertEqual(out["webrtc_rtt_ms_last"], 32.0)

    def test_selected_pair_never_borrows_another_pairs_rtt(self):
        out = webrtc_summary([stats_line({
            "inbound-rtp.kind": "video",
            "transport.selectedCandidatePairId": "active",
            "candidate-pair.id": "active", "candidate-pair.state": "succeeded",
            "candidate-pair-old.state": "succeeded", "candidate-pair-old.nominated": "true",
            "candidate-pair-old.bytesReceived": "555", "candidate-pair-old.currentRoundTripTime": "0.041",
        })])
        self.assertNotIn("webrtc_rtt_ms_last", out)

    def test_codec_matches_the_same_video_as_the_delay(self):
        for selected, codec in (("primary", "AV1"), ("other", "H264")):
            with self.subTest(selected=selected):
                out = webrtc_summary([stats_line({
                    "codec.mimeType": "video/AV1", "codec.id": "primary",
                    "codec-other.mimeType": "video/H264",
                    "inbound-rtp.kind": "video", "inbound-rtp.bytesReceived": "15",
                    "inbound-rtp.codecId": "primary", "inbound-rtp.framesDecoded": "1",
                    "inbound-rtp.totalDecodeTime": "2",
                    "inbound-rtp-V.kind": "video", "inbound-rtp-V.bytesReceived": "20",
                    "inbound-rtp-V.codecId": selected, "inbound-rtp-V.framesDecoded": "50",
                    "inbound-rtp-V.totalDecodeTime": "1",
                })])
                self.assertEqual(out["webrtc_codec"], codec)
                self.assertEqual(out["webrtc_decode_ms_mean"], 20.0)

    def test_codec_fallback_does_not_guess_between_media_codecs(self):
        entries = {"inbound-rtp.kind": "video", "codec.mimeType": "video/rtx",
                   "codec-a.mimeType": "video/AV1"}
        self.assertEqual(webrtc_summary([stats_line(entries)])["webrtc_codec"], "AV1")
        missing = {**entries, "inbound-rtp.codecId": "absent"}
        self.assertNotIn("webrtc_codec", webrtc_summary([stats_line(missing)]))
        entries["codec-b.mimeType"] = "video/H264"
        self.assertNotIn("webrtc_codec", webrtc_summary([stats_line(entries)]))

    def test_websocket_session_has_no_summary(self):
        self.assertEqual(webrtc_summary(["fps 31.0", "latency 7.0"]), {})
        self.assertEqual(webrtc_summary([]), {})
        self.assertEqual(webrtc_summary(["webrtc_statistics_info 1"]), {})

    def test_transport_requires_evidence_and_counters_do_not_mix_displays(self):
        queue = 'webrtc_pacer_queue_bytes{display="primary",kind="video"} 32768'
        ws = 'websockets_gate_events{display="primary",event="triggered"} '
        self.assertNotIn("transport_observed", summarize_video([queue, ws + "0"]))
        self.assertEqual(summarize_video([ws + "2"])["transport_observed"], "websockets")
        self.assertEqual(summarize_video([fixture(), ws + "2"])["transport_observed"], "mixed")
        report = summarize_video([fixture(), queue, queue.replace("primary", "other").replace("32768", "50"),
                                  'webrtc_pacer_events{event="gop_resets",display="primary"} 3',
                                  'webrtc_pacer_events{event="video_dropped",display="primary"} 859',
                                  'webrtc_pacer_events{event="stale_resets",display="primary"} Inf'])
        self.assertEqual(report["transport_observed"], "webrtc")
        self.assertEqual(report["pacer_video_queue_bytes_last"], 32768)
        self.assertEqual(report["pacer_gop_resets"], 3)
        self.assertEqual(report["pacer_video_dropped"], 859)
        self.assertNotIn("pacer_stale_resets", report)

    def test_missing_remote_candidate_is_not_proof_of_a_direct_connection(self):
        self.assertNotIn("webrtc_media_path", webrtc_summary([fixture().replace('remoteCandidateId="RC1"', 'remoteCandidateId="missing"')]))

    def test_video_uses_its_own_transport_not_the_busiest_selected_pair(self):
        line = fixture().replace('inbound-rtp.kind="video"', 'inbound-rtp.kind="video",inbound-rtp.transportId="tv"')
        line = line.replace('candidate-pair-CPx_y.bytesReceived="0"',
                            'candidate-pair-CPx_y.bytesReceived="300",transport-tv.selectedCandidatePairId="CPx_y"')
        self.assertEqual(webrtc_summary([line])["webrtc_rtt_ms_last"], 41)

    def test_last_audio_pair_cannot_supply_a_disconnected_videos_rtt(self):
        out = webrtc_summary([stats_line({
            "inbound-rtp.kind": "video", "inbound-rtp.transportId": "tv",
            "inbound-rtp.frameWidth": "1280", "inbound-rtp.frameHeight": "720",
            "inbound-rtp-a.kind": "audio", "inbound-rtp-a.transportId": "ta",
            "transport-tv.selectedCandidatePairId": "gone",
            "transport-ta.selectedCandidatePairId": "audio",
            "candidate-pair-audio.state": "succeeded", "candidate-pair-audio.nominated": "true",
            "candidate-pair-audio.currentRoundTripTime": "0.112",
        })])
        self.assertNotIn("webrtc_rtt_ms_last", out)
        self.assertEqual((out["webrtc_frame_width"], out["webrtc_frame_height"]), (1280, 720))

    def test_delayed_video_is_visible_despite_healthy_fps_and_round_trip(self):
        out = webrtc_summary([stats_line({
            "inbound-rtp.kind": "video",
            "inbound-rtp.framesPerSecond": "30",
            "inbound-rtp.framesDecoded": "4073",
            "inbound-rtp.jitterBufferDelay": "2187.586053",
            "inbound-rtp.jitterBufferTargetDelay": "199.896347",
            "inbound-rtp.jitterBufferEmittedCount": "4074",
            "inbound-rtp.totalDecodeTime": "103.990855",
            "inbound-rtp.totalProcessingDelay": "2291.887231",
            "inbound-rtp.freezeCount": "29",
            "inbound-rtp.totalFreezesDuration": "31.793",
            "inbound-rtp-audio.kind": "audio",
            "inbound-rtp-audio.jitterBufferDelay": "102537.6",
            "inbound-rtp-audio.jitterBufferEmittedCount": "2138880",
            "transport.selectedCandidatePairId": "video",
            "candidate-pair.id": "video",
            "candidate-pair.state": "succeeded",
            "candidate-pair.currentRoundTripTime": "0.032",
        })])
        self.assertEqual(out["webrtc_frames_per_second"], 30)
        self.assertEqual(out["webrtc_rtt_ms_last"], 32)
        self.assertEqual(out["webrtc_jitter_buffer_ms_mean"], 536.96)
        self.assertEqual(out["webrtc_jitter_buffer_target_ms_mean"], 49.07)
        self.assertEqual(out["webrtc_decode_ms_mean"], 25.53)
        self.assertEqual(out["webrtc_processing_ms_mean"], 562.7)
        self.assertEqual(out["webrtc_freezes"], 29)
        self.assertEqual(out["webrtc_freeze_seconds"], 31.793)

    def test_video_delay_requires_valid_totals_and_completed_frames(self):
        for count in ("0", "nan", "-1", "0.5"):
            with self.subTest(count=count):
                out = webrtc_summary([stats_line({
                    "inbound-rtp.kind": "video",
                    "inbound-rtp.framesDecoded": count,
                    "inbound-rtp.jitterBufferEmittedCount": count,
                    "inbound-rtp.jitterBufferDelay": "100",
                    "inbound-rtp.totalDecodeTime": "1",
                    "inbound-rtp.totalProcessingDelay": "nan",
                    "inbound-rtp.jitterBufferTargetDelay": "-1",
                })])
                self.assertFalse(any(key.endswith("_ms_mean") for key in out))

    def test_missing_and_invalid_totals_do_not_hide_valid_zeroes(self):
        out = webrtc_summary([stats_line({
            "inbound-rtp.kind": "video", "inbound-rtp.framesDecoded": "15",
            "inbound-rtp.jitterBufferEmittedCount": "16",
            "inbound-rtp.jitterBufferDelay": "0", "inbound-rtp.jitterBufferTargetDelay": "-1",
            "inbound-rtp.totalProcessingDelay": "nan", "inbound-rtp.freezeCount": "0.1",
            "inbound-rtp.totalFreezesDuration": "0",
        })])
        self.assertEqual(out, {"webrtc_frames_decoded": 15, "webrtc_freeze_seconds": 0,
                               "webrtc_jitter_buffer_ms_mean": 0})

    def test_overflow_does_not_prevent_saving_the_report(self):
        out = webrtc_summary([stats_line({
            "inbound-rtp.kind": "video", "inbound-rtp.framesDecoded": "1024",
            "inbound-rtp.totalDecodeTime": "1e308", "inbound-rtp.jitter": "1e308",
            "inbound-rtp.jitterBufferEmittedCount": "1", "inbound-rtp.jitterBufferDelay": "1e308",
            "inbound-rtp.packetsLost": "1e308", "inbound-rtp.packetsReceived": "2",
            "transport.selectedCandidatePairId": "video", "candidate-pair.id": "video",
            "candidate-pair.state": "succeeded", "candidate-pair.currentRoundTripTime": "1e308",
            "candidate-pair.totalRoundTripTime": "1e308", "candidate-pair.responsesReceived": "1",
        })])
        json.dumps(out, allow_nan=False)
        self.assertEqual(out["webrtc_decode_ms_mean"], 1e308 / 1024 * 1000)
        self.assertNotIn("webrtc_jitter_buffer_ms_mean", out)
        self.assertNotIn("webrtc_packets_lost", out)
        self.assertNotIn("webrtc_packet_loss_percent", out)
        self.assertNotIn("webrtc_rtt_ms_last", out)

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
