#!/usr/bin/env python3
"""Generate v3 final synthetic holdout from eighty previously unused speakers."""
import argparse
import copy
import json
from pathlib import Path

import numpy as np

from train_nimmy import generate, write_json


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--workers", type=int, default=6)
    parser.add_argument("--assets-dir", type=Path,
                        default=Path(__file__).resolve().parents[2] / "apps/mobile/android/app/src/main/assets")
    args = parser.parse_args()
    base = json.loads((args.work_dir / "config.json").read_text())
    reserved = np.random.default_rng(base["seed"]).permutation(600).tolist()[520:600]
    previous = set(sum(base["speaker_splits"].values(), []))
    if previous & set(reserved) or len(reserved) != 80:
        raise ValueError("Fresh holdout speaker independence failed")
    config = copy.deepcopy(base)
    config["seed"] += 3000000
    config["speaker_splits"] = {"test": reserved}
    config["positive_variants"] = {"test": 5}
    config["workers"] = args.workers
    config["purpose"] = "v3 untouched final evaluation only; no classifier used during generation"
    config["reserved_speaker_derivation"] = "permutation(base_seed20261210,600)[520:600]"
    work = args.work_dir / "fresh_eval"
    work.mkdir(parents=True, exist_ok=True)
    if (work / "config.json").exists():
        raise ValueError("Fresh holdout already exists; refuse accidental regeneration")
    write_json(work / "config.json", config)
    (work / "downloads").symlink_to(args.work_dir / "downloads", target_is_directory=True)
    generate(work, args.assets_dir, config)
    print(json.dumps({"fresh_speakers": 80, "positive_clips": 800, "near_miss_clips": 1600,
                      "classifier_scores_computed": False, "output": str(work)}), flush=True)


if __name__ == "__main__":
    main()
