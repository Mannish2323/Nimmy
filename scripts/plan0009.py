"""Portable Plan0009 entry point. No credentials, network or package install."""
import json
from pathlib import Path
import re
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "services/voice-agent"))
from app import protocol as wire


class VoiceContract(unittest.TestCase):
    def test_hinglish_speech(self):
        text = "नमस्ते Manish, aaj kya plan hai?"
        packet = dict(v=1, type="speak", request_id="turn_1", text=text)
        msg = wire.decode_client_message(json.dumps(packet).encode())
        self.assertEqual((msg.request_id, msg.text), ("turn_1", text))

    def test_capture_lifecycle(self):
        for kind in ("capture.start", "capture.stop", "capture.cancel", "speak.stop"):
            msg = wire.decode_client_message(json.dumps(dict(v=1, type=kind, request_id="r1")))
            self.assertEqual((msg.type, msg.request_id), (kind, "r1"))

    def test_no_tool_authority(self):
        for kind in ("tool.execute", "approve", "memory.write"):
            with self.assertRaises(wire.ProtocolError):
                wire.decode_client_message(json.dumps(dict(v=1, type=kind, request_id="r1")))

    def test_final_transcript(self):
        item = wire.transcript_event(request_id="r1", text="नमस्ते Nimmy", is_final=True)
        self.assertEqual(item["text"], "नमस्ते Nimmy")
        self.assertTrue(item["final"])

    @unittest.skipUnless(hasattr(wire, "serialize_server_event"),
                         "Legacy transport lacks byte-aware serialization. Use the rebuild branch.")
    def test_transcript_budget(self):
        for final in (True, False):
            event = wire.transcript_event(request_id="r1", text="निम्मी " * 3000,
                                          is_final=final, language="hi")
            raw = wire.serialize_server_event(event)
            self.assertLessEqual(len(raw.encode()), wire.MAX_PACKET_BYTES)
            self.assertEqual(json.loads(raw)["final"], final)
            self.assertTrue(json.loads(raw)["text"])


def main():
    plan = (ROOT / "Plan0009.md").read_text(encoding="utf-8")
    tasks = re.findall(r"^- \[([ xX])\] (P\d{2}) · (.+)$", plan, re.M)
    if [row[1] for row in tasks] != [f"P{i:02}" for i in range(1, 12)]:
        raise SystemExit("Plan0009 queue is incomplete or out of order")
    pending = [row for row in tasks if row[0] == " "]
    print("# Plan0009 · Nimmy")
    print(f"\n{len(pending)} open gates. Local voice contract checks only.\n")
    for _, code, task in pending:
        print(f"- {code} · {task.split('. ')[0]}")
    if pending:
        print(f"\nNext task · {pending[0][1]} · {pending[0][2]}")
    print("\nLive audio and real device evidence require separate checks.", flush=True)
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(VoiceContract)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    return 0 if result.wasSuccessful() else 1


if __name__ == "__main__":
    sys.exit(main())
