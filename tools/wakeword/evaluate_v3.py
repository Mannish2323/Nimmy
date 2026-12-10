#!/usr/bin/env python3
"""Freeze v3, then evaluate once on fresh synthetic speakers and real recordings.

The v2 failed benchmark is development/training data for v3. It is never reported
as a new independent test. Fresh test outcomes cannot change this frozen model.
"""
from __future__ import annotations
import argparse
import json
import os
from pathlib import Path
import time

os.environ["ORT_DISABLE_TELEMETRY"] = "1"
import numpy as np
import onnx
import torch
import soundfile as sf

from fit_nimmy import Classifier, ExportedClassifier, OnnxScorer, false_events, records
from frontend import ASSET_HASHES, Frontend, session, sha256
from train_nimmy import PHRASES, write_json

VERSION = "nimmy-experimental-20261210-v3"


def synthetic_metrics(scores, rows):
    result = {"phrase_recall": {}}
    for phrase in PHRASES:
        mask = np.array([row["label"] == 1 and row["phrase"] == phrase for row in rows])
        count = int(np.sum(scores[mask] > 0.5))
        result["phrase_recall"][phrase] = {"detected": count, "total": int(mask.sum()), "recall": count / int(mask.sum())}
    negative = np.array([row["label"] == 0 for row in rows])
    false = int(np.sum(scores[negative] > 0.5))
    result.update({"near_miss_false_clips": false, "near_miss_clips": int(negative.sum()),
                   "near_miss_false_clip_rate": false / int(negative.sum()),
                   "scored_windows_per_clip": 32, "comparison": "float32 ONNX score >0.5"})
    return result


def metadata(work, candidate, evaluation):
    config = json.loads((work / "config.json").read_text())
    lineage = []
    for version in ["v1", "v2", "v3"]:
        directory = work / "experiments" / version / "candidate"
        calibration = json.loads((directory / "calibration.json").read_text())
        lineage.append({"version": version, "checkpointSha256": sha256(directory / "best.pt"),
                        "fitManifestSha256": sha256(directory / "fit_manifest.json"),
                        "selectedStep": calibration["selected_step"]})
    result = {
        "schemaVersion": 1, "modelVersion": VERSION, "experimental": True,
        "phrases": ["Hey Nimmy", "Nimmy"], "threshold": 0.5, "cooldownMs": 2500,
        "warmupFrames": 25, "sampleRate": 16000, "frameSamples": 1280,
        "inputShape": [1, 16, 96], "outputShape": [1, 1],
        "assets": {**ASSET_HASHES, "wakeword/nimmy.onnx": sha256(candidate / "nimmy.onnx"),
                   "wakeword/nimmy.golden.json": sha256(candidate / "nimmy.golden.json")},
        "provenance": {
            "classifierLicense": "CC-BY-NC-SA-4.0", "lineage": lineage,
            "trainingConfigSha256": sha256(work / "config.json"),
            "v2RecipeSha256": sha256(work / "experiments/v2/recipe.json"),
            "v3Recipe": json.loads((work / "experiments/v3/recipe.json").read_text()),
            "voice": config["voice"], "ownerRecordingsUsed": False,
            "negativeTrainingData": {"source": "https://huggingface.co/datasets/davidscripka/openwakeword_features",
                                     "license": "CC-BY-NC-SA-4.0",
                                     "manifestSha256": sha256(work / "negative_data/manifest.json")},
            "benchmarkReuse": "The10.6966h benchmark failed v2 and was then used as DEVELOPMENT/TRAINING forv3; itsv2 result remains archived and is not a v3 independent result",
            "freshPositiveConfigSha256": sha256(work / "fresh_eval/config.json"),
            "evidencePath": "tools/wakeword/evidence/v3/README.md",
            "scoreMeaning": "Sigmoid of trained logit minus calibration/development-selected operating logit;0.5 is the selected operating point, not a calibrated intent probability"},
        "evaluation": evaluation,
    }
    acquisition_path = work / "independent_eval/acquisition_manifest.json"
    if acquisition_path.exists():
        acquisition = json.loads(acquisition_path.read_text())
        result["provenance"]["freshNegativeAcquisitionManifestSha256"] = sha256(acquisition_path)
        result["provenance"]["freshNegativeSources"] = {
            "sourcePages": acquisition["source_pages"],
            "archiveChecksums": {name: {"url": item["source_url"], "sha256": item["sha256"]}
                                 for name, item in acquisition["archives"].items()},
            "summaries": acquisition["sources"],
            "licenses": {"librispeech_test_other": "CC-BY-4.0", "esc50_folds_4_5": "CC-BY-NC-3.0; individual clip credits in source LICENSE"},
            "esc50Revision": acquisition["esc50_commit"],
            "knownLimits": acquisition["known_limits"]}
    if (work / "independent_eval/features/records.jsonl").exists():
        result["provenance"]["freshNegativeRecordsSha256"] = sha256(work / "independent_eval/features/records.jsonl")
    write_json(candidate / "nimmy.metadata.json", result)
    if (candidate / "nimmy.metadata.json").stat().st_size > 262144:
        raise ValueError("Metadata exceeds native size bound")


@torch.inference_mode()
def export(work, assets):
    candidate = work / "experiments/v3/candidate"
    if (candidate / "frozen.json").exists():
        raise ValueError("V3 already frozen; refuse silent model replacement")
    checkpoint = torch.load(candidate / "best.pt", map_location="cpu", weights_only=True)
    architecture, calibration = checkpoint["architecture"], checkpoint["calibration"]
    model = Classifier(architecture["layer_dim"], architecture["blocks"], architecture["dropout"])
    model.load_state_dict(checkpoint["state_dict"])
    exported = ExportedClassifier(model.eval(), calibration["operating_logit"]).eval()
    fixed = candidate / "nimmy.onnx"
    batch = candidate / "nimmy.batch-validation.onnx"
    torch.onnx.export(exported, torch.zeros(1, 16, 96), str(fixed), input_names=["embeddings"],
                      output_names=["score"], opset_version=13, dynamo=False)
    torch.onnx.export(exported, torch.zeros(1, 16, 96), str(batch), input_names=["embeddings"],
                      output_names=["score"], opset_version=13, dynamo=False,
                      dynamic_axes={"embeddings": {0: "batch"}, "score": {0: "batch"}})
    graph = onnx.load(fixed)
    onnx.checker.check_model(graph)
    onnx.checker.check_model(onnx.load(batch))
    if graph.ir_version > 10:
        raise ValueError("ONNX IR incompatible with Android")
    scorer = OnnxScorer(fixed, batch)
    sequences = np.load(work / "synthetic/calibration_stream_embeddings.npy", mmap_mode="r")
    rows = records(work, "calibration")
    scores = scorer.maximum_replay(sequences)
    calibration_report = synthetic_metrics(scores, rows)
    calibration_report["general_negative_false_windows"] = int(np.sum(scorer.predict(np.load(
        work / "negative_data/acav_calibration.npy", mmap_mode="r")) > 0.5))
    calibration_report["general_negative_windows"] = 8000
    calibration_report["fresh_final_test_outcomes_examined"] = False
    write_json(candidate / "calibration_exported.json", calibration_report)
    if min(x["recall"] for x in calibration_report["phrase_recall"].values()) < 0.80:
        raise ValueError("Exported calibration recall is below preview gate; fresh holdout remains untouched")
    positives = [i for i, row in enumerate(rows) if row["label"] == 1]
    negatives = [i for i, row in enumerate(rows) if row["label"] == 0]
    positive_index = max(positives, key=lambda i: scores[i])
    negative_index = min(negatives, key=lambda i: scores[i])
    golden_cases, differences = [], []
    fixed_session = session(fixed)
    for index in [positive_index, negative_index]:
        windows = np.lib.stride_tricks.sliding_window_view(sequences[index], 16, axis=0).transpose(0, 2, 1)
        window_scores = scorer.predict(windows)
        position = int(np.argmax(window_scores)) if index == positive_index else int(np.argmin(window_scores))
        feature = np.array(windows[position:position + 1], dtype=np.float32)
        probability = float(fixed_session.run(None, {"embeddings": feature})[0][0, 0])
        differences.append(abs(probability - float(exported(torch.from_numpy(feature)).item())))
        golden_cases.append({"name": f"calibration_{rows[index]['id']}",
                             "embeddings": feature[0].tolist(), "probability": probability})
    for index in np.random.default_rng(20261213).choice(len(sequences), 128, replace=False):
        feature = np.array(sequences[index:index + 1, -16:], dtype=np.float32)
        actual = float(fixed_session.run(None, {"embeddings": feature})[0][0, 0])
        differences.append(abs(actual - float(exported(torch.from_numpy(feature)).item())))
    frontend = Frontend(assets)
    pcm, rate = sf.read(work / rows[positive_index]["wave_file"], dtype="int16")
    assert rate == 16000
    speech = np.concatenate((np.zeros(33280, dtype=np.int16), pcm, np.zeros(7680, dtype=np.int16)))
    t = np.arange(51200, dtype=np.float64) / 16000
    tones = np.rint(5000 * np.sin(2 * np.pi * 440 * t) + 1200 * np.sin(2 * np.pi * 997 * t)).astype(np.int16)
    streaming = []
    for name, signal in [("deterministic_tones", tones), ("calibration_nimmy_speech", speech)]:
        frontend.reset()
        probabilities = []
        for start in range(0, len(signal), 1280):
            feature, ready = frontend.frame(signal[start:start + 1280])
            probabilities.append(float(fixed_session.run(None, {"embeddings": feature[None]})[0][0, 0]) if ready else 0.0)
        streaming.append({"name": name, "pcm16": signal.tolist(), "probabilities": probabilities,
                          "finalEmbedding": frontend.embeddings[-1].tolist()})
    golden = {"schemaVersion": 1, "tolerance": 1e-4, "warmupFrames": 25,
              "cases": golden_cases, "streamingCases": streaming}
    (candidate / "nimmy.golden.json").write_text(json.dumps(golden, separators=(",", ":"), allow_nan=False) + "\n")
    parity = {"cases": len(differences), "maximum_absolute_difference": max(differences),
              "tolerance": 1e-4, "passed": max(differences) <= 1e-4,
              "ir_version": graph.ir_version, "opset": 13,
              "input_shape": [1, 16, 96], "output_shape": [1, 1]}
    if not parity["passed"] or max(streaming[1]["probabilities"]) <= 0.5:
        raise ValueError("Export/golden parity gate failed")
    frozen = {"modelVersion": VERSION, "model_sha256": sha256(fixed),
              "checkpoint_sha256": sha256(candidate / "best.pt"),
              "batch_model_sha256": sha256(batch), "golden_sha256": sha256(candidate / "nimmy.golden.json"),
              "operating_logit": calibration["operating_logit"], "threshold": 0.5,
              "comparison": "float32 ONNX score >0.5", "calibration": calibration_report,
              "onnx_parity": parity, "fresh_final_test_outcomes_examined": False,
              "acceptance": "each fresh phrase recall>=0.80; fresh near-miss cliprate<=0.02; both aggregate and each fresh negative corpus<=1false event/source-hour; independentnegativeaudio>=6hours; ONNXparitypass"}
    write_json(candidate / "frozen.json", frozen)
    metadata(work, candidate, {"experimental_integration_gate": {"passed": False,
             "reason": "Fresh independent evaluation pending", "production_validated": False},
             "calibration": calibration_report, "onnx_parity": parity})
    print(json.dumps({"event": "v3_frozen", **frozen}), flush=True)


def evaluate(work):
    started = time.monotonic()
    candidate = work / "experiments/v3/candidate"
    if (candidate / "evaluation.json").exists():
        raise ValueError("Fresh final evaluation already exists; refuse silent repeated final evaluation")
    required = [work / "fresh_eval/synthetic/test_stream_embeddings.npy",
                work / "independent_eval/features/embeddings.npy",
                work / "independent_eval/features/records.jsonl",
                work / "independent_eval/features/manifest.json"]
    if not all(path.exists() for path in required):
        raise ValueError("All independent feature caches and their completion manifest must exist before any fresh scores are computed")
    frozen = json.loads((candidate / "frozen.json").read_text())
    if (sha256(candidate / "nimmy.onnx") != frozen["model_sha256"]
            or sha256(candidate / "best.pt") != frozen["checkpoint_sha256"]
            or sha256(candidate / "nimmy.batch-validation.onnx") != frozen["batch_model_sha256"]
            or sha256(candidate / "nimmy.golden.json") != frozen["golden_sha256"]):
        raise ValueError("Frozen model/checkpoint changed")
    scorer = OnnxScorer(candidate / "nimmy.onnx", candidate / "nimmy.batch-validation.onnx")
    fresh = work / "fresh_eval"
    fresh_rows = records(fresh, "test")
    fresh_config = json.loads((fresh / "config.json").read_text())
    previous = json.loads((work / "config.json").read_text())["speaker_splits"]
    if set(fresh_config["speaker_splits"]["test"]) & set(sum(previous.values(), [])):
        raise ValueError("Fresh synthetic speakers overlap previous data")
    fresh_scores = scorer.maximum_replay(np.load(fresh / "synthetic/test_stream_embeddings.npy", mmap_mode="r"))
    positive_result = synthetic_metrics(fresh_scores, fresh_rows)
    positive_result["previously_unused_speakers"] = 80
    positive_result["owner_voice_tested"] = False
    root = work / "independent_eval"
    negative_rows = [json.loads(line) for line in (root / "features/records.jsonl").read_text().splitlines()]
    embeddings = np.load(root / "features/embeddings.npy", mmap_mode="r")
    by_source, recording_results = {}, []
    for row in negative_rows:
        sequence = embeddings[row["feature_start"]:row["feature_end"]]
        windows = np.lib.stride_tricks.sliding_window_view(sequence, 16, axis=0).transpose(0, 2, 1)
        score = scorer.predict(windows)[1:]  # exclude the priming-only window
        events = false_events(score, 0.5, 32)
        source_frames = row["source_audio_frames"]
        source_events = sum(index < source_frames for index in events)
        tail_events = len(events) - source_events
        group = by_source.setdefault(row["source"], {"recordings": 0, "source_seconds": 0.0,
                    "false_events": 0, "source_audio_events": 0, "tail_events": 0,
                    "scored_windows": 0, "maximum_score": 0.0})
        group["recordings"] += 1
        group["source_seconds"] += row["duration_seconds"]
        group["false_events"] += len(events)
        group["source_audio_events"] += source_events
        group["tail_events"] += tail_events
        group["scored_windows"] += len(score)
        group["maximum_score"] = max(group["maximum_score"], float(score.max()))
        recording_results.append({"id": row["id"], "source": row["source"],
                                  "false_events": len(events), "source_audio_events": source_events,
                                  "tail_events": tail_events, "maximum_score": float(score.max()),
                                  "event_frame_indices_after_priming": events})
    for group in by_source.values():
        group["hours"] = group["source_seconds"] / 3600
        group["false_events_per_hour"] = group["false_events"] / group["hours"]
    total_hours = sum(group["hours"] for group in by_source.values())
    total_events = sum(group["false_events"] for group in by_source.values())
    passed = (all(v["recall"] >= 0.80 for v in positive_result["phrase_recall"].values())
              and positive_result["near_miss_false_clip_rate"] <= 0.02
              and total_hours >= 6
              and total_events / total_hours <= 1
              and all(group["false_events_per_hour"] <= 1 for group in by_source.values())
              and frozen["onnx_parity"]["passed"])
    result = {"model_version": VERSION, "model_sha256": frozen["model_sha256"], "experimental": True,
              "threshold": 0.5, "comparison": "float32 ONNX score >0.5", "cooldown_ms": 2500,
              "synthetic_streaming_test": positive_result,
              "fresh_negative_test": {"by_source": by_source, "hours": total_hours,
                     "false_events": total_events, "false_events_per_hour": total_events / total_hours,
                     "feature_manifest_sha256": sha256(root / "features/records.jsonl"),
                     "packed_features_sha256": sha256(root / "features/embeddings.npy"),
                     "protocol": "Independent source recordings streamed after2.08s silent priming, cooldown reset per recording. Count source and0.48s-tail events; denominator real sourceaudio only. Exclude priming-only window. Not an uninterrupted household/phone recording."},
              "onnx_parity": frozen["onnx_parity"],
              "scoring_contract": {"boundary_fixed_graph_rechecks": scorer.boundary_rechecks,
                                   "boundary_decision_changes": scorer.boundary_decision_changes},
              "calibration_exported": frozen["calibration"],
              "former_v2_benchmark": {"status": "DEVELOPMENT AND TRAINING forv3",
                     "v2_independent_result": {"hours": 10.696555555555555, "false_events": 115, "false_events_per_hour": 10.751124453354663}},
              "experimental_integration_gate": {"passed": passed, "definition": frozen["acceptance"],
                                                 "production_validated": False},
              "real_owner_audio_tested": False, "physical_android_tested": False,
              "limitations": ["All positive examples remain synthetic; real-owner pronunciation/accent unverified",
                   "Fresh negatives cover read speech and environmental clips, not a continuous household trial",
                   "No fresh independent music or television benchmark; music in the former v2 benchmark is development data",
                   "Formerv2test stream was reused forv3training and cannot validatev3independently",
                   "Wake detection is not speaker authentication; physicalAndroid lifecycle/battery testing remains"],
              "elapsed_seconds": time.monotonic() - started}
    (candidate / "fresh_negative_recording_results.jsonl").write_text("".join(json.dumps(row) + "\n" for row in recording_results))
    write_json(candidate / "evaluation.json", result)
    metadata(work, candidate, result)
    write_json(work / "run_checkpoint.json", {"stage": "v3_final_evaluation_complete", "quality_gate": "PASS" if passed else "FAIL",
                                             "fresh_final_test_outcomes_examined": True, "result": result})
    print(json.dumps({"event": "v3_final_evaluation_complete", "result": result}), flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=["export", "evaluate"])
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--assets-dir", type=Path,
                        default=Path(__file__).resolve().parents[2] / "apps/mobile/android/app/src/main/assets")
    args = parser.parse_args()
    torch.set_num_threads(2)
    torch.set_num_interop_threads(1)
    if args.stage == "export":
        export(args.work_dir, args.assets_dir)
    else:
        evaluate(args.work_dir)


if __name__ == "__main__":
    main()
