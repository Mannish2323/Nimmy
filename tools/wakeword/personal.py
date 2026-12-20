#!/usr/bin/env python3
"""Local F15 training and held-out evaluation; never installs or uploads assets."""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re

os.environ['ORT_DISABLE_TELEMETRY'] = '1'
import numpy as np
import soundfile as sf
from scipy.signal import resample_poly

PHRASES = ('Nimmy', 'Hey Nimmy')
SPLITS = ('train', 'calibration', 'test')
ROLES = ('positive', 'near_miss', 'ambient', 'noise')
LICENSES = {'CC0-1.0', 'CC-BY-4.0', 'CC-BY-SA-4.0', 'CC-BY-NC-4.0',
            'CC-BY-NC-SA-4.0', 'CC-BY-NC-3.0', 'consented-private'}
RATE, FRAME, TAIL, COOLDOWN = 16000, 1280, 6, 32
SEED = 20261210
V3_SHA = 'bc7fa959aab12a19e6bf492a42338a5b47bca7b00b14a7c09f5832434ac86f74'
ASSETS = Path(__file__).resolve().parents[2] / 'apps/mobile/android/app/src/main/assets'


def sha(path):
    h = hashlib.sha256()
    with Path(path).open('rb') as f:
        for chunk in iter(lambda: f.read(1048576), b''):
            h.update(chunk)
    return h.hexdigest()


def write_once(path, value):
    with Path(path).open('x') as f:
        json.dump(value, f, indent=2, allow_nan=False)
        f.write('\n')


def read_json(path):
    return json.loads(Path(path).read_text())


def require(condition, message):
    if not condition:
        raise ValueError(message)


def audit(manifest, audio_root):
    """Check provenance and split separation before any model scoring."""
    root = Path(audio_root).resolve()
    rows, digests, groups, speakers, source_ids = [], set(), {}, {}, set()
    for i, line in enumerate(Path(manifest).read_text().splitlines(), 1):
        if not line.strip():
            continue
        r = json.loads(line)
        for field in ('path', 'sha256', 'split', 'role', 'source', 'source_id',
                      'license', 'permission_ref', 'group', 'speaker', 'accent',
                      'condition', 'transcript'):
            require(isinstance(r.get(field), str) and r[field].strip(), f'Row {i}: missing {field}')
        require(r.get('reviewed') is True and isinstance(r.get('owner'), bool),
                f'Row {i}: review/owner flag required')
        require(r['split'] in SPLITS and r['role'] in ROLES, f'Row {i}: invalid split or role')
        require(r['license'] in LICENSES, f'Row {i}: unapproved license')
        require(r['role'] != 'noise' or r['split'] == 'train', 'Noise augmentation must be train-only')
        require(not r['owner'] or r['license'] == 'consented-private', 'Owner recordings must be private')
        require(not r['owner'] or r['speaker'] == 'owner', 'Use one pseudonym owner')
        require(r['owner'] or r['speaker'] != 'owner', 'Reserved speaker owner')
        require(r['role'] != 'positive' or r['transcript'] in PHRASES, 'Positive must be exactly one target phrase')
        if r['role'] != 'positive':
            require(not re.search(r'\bnimmy\b', r['transcript'], re.I), 'Target in negative transcript')
        require(r['source'] != 'ai4bharat/Svarah' or
                (r['split'] == 'test' and r['role'] == 'ambient' and r['license'] == 'CC-BY-4.0'),
                'Svarah reserved for fresh negative evaluation')
        require(r['source'] != 'personal-environment' or
                (r['role'] == 'ambient' and r['license'] == 'consented-private'),
                'Personal environment requires consented ambient audio')
        require(r['source'] != 'LibriSpeech/train-clean-100' or
                (r['split'] == 'train' and r['role'] == 'ambient' and r['license'] == 'CC-BY-4.0'),
                'LibriSpeech train-clean-100 reserved for training negatives')
        require(not Path(r['path']).is_absolute(), 'Audio path must be relative')
        path = (root / r['path']).resolve()
        require(path.is_relative_to(root) and path.is_file(), 'Audio must exist under audio root')
        digest = sha(path)
        require(digest == r['sha256'] and digest not in digests, 'Hash mismatch or duplicate audio')
        digests.add(digest)
        key = (r['source'], r['source_id'])
        require(key not in source_ids, 'Duplicate source recording ID')
        source_ids.add(key)
        # IDs are global pseudonyms, not per-dataset aliases. Owner is the sole
        # exception to speaker-disjoint splitting; owner sessions remain disjoint.
        require(groups.setdefault(r['group'], r['split']) == r['split'], 'Session/source leakage')
        if not r['owner'] and r['speaker'] != 'non-speech':
            require(speakers.setdefault(r['speaker'], r['split']) == r['split'], 'Speaker leakage')
        require(r['speaker'] != 'non-speech' or r['role'] in ('ambient', 'noise'), 'Speech needs speaker ID')
        info = sf.info(path)
        seconds = info.frames / info.samplerate
        require(0.25 <= seconds <= 3600, 'Audio duration out of range (0.25 s to 1 h)')
        if r['role'] in ('positive', 'near_miss'):
            require(seconds <= 5, 'Phrase trial must be <=5 seconds')
        rows.append(dict(r, file=path, seconds=seconds, id=f'row-{i:06d}'))
    require(rows, 'Empty manifest')
    return rows


def pcm16(path):
    samples, sr = sf.read(path, dtype='float32', always_2d=True)
    x = samples.mean(axis=1)
    require(np.isfinite(x).all(), 'Non-finite audio')
    if sr != RATE:
        gcd = math.gcd(sr, RATE)
        x = resample_poly(x, RATE // gcd, sr // gcd)
    return np.clip(np.rint(x * 32768), -32768, 32767).astype(np.int16)


def augment(pcm, noise, rng):
    """Train-only speed, level, placement, short echoes and licensed noise."""
    x = pcm.astype(np.float32) / 32768
    speed = rng.uniform(.9, 1.12)
    x = np.interp(np.arange(0, len(x), speed), np.arange(len(x)), x)
    x *= 10 ** (rng.uniform(-9, 3) / 20)
    delay = int(rng.uniform(.02, .09) * RATE)
    if len(x) > delay:
        x[delay:] += rng.uniform(.05, .25) * x[:-delay].copy()
    x = np.pad(x, (int(rng.uniform(0, .4) * RATE), int(rng.uniform(0, .2) * RATE)))
    if noise is not None:
        n = noise.astype(np.float64) / 32768
        require(np.any(n), 'Silent augmentation noise')
        n = np.resize(np.roll(n, int(rng.integers(len(n)))), len(x))
        rms = lambda a: np.sqrt(np.mean(a * a))
        x += n * (rms(x) / max(rms(n), 1e-8)) * 10 ** (-rng.uniform(5, 25) / 20)
    else:
        x += rng.normal(0, .001, len(x))
    return np.clip(np.rint(x * 32768), -32768, 32767).astype(np.int16)


def windows(frontend, pcm):
    """No priming-only scores; one full stream and tail, no internal resets."""
    frontend.reset()
    for _ in range(26):
        frontend.frame(np.zeros(FRAME, dtype=np.int16))
    padded = np.pad(pcm, (0, (-len(pcm)) % FRAME + TAIL * FRAME))
    for start in range(0, len(padded), FRAME):
        w, ready = frontend.frame(padded[start:start + FRAME])
        require(ready and w.shape == (16, 96) and np.isfinite(w).all(), 'Invalid frontend output')
        yield w


def events(scores, threshold=.5):
    next_frame, count = 0, 0
    for i, score in enumerate(scores):
        require(np.isfinite(score) and 0 <= score <= 1, 'Non-finite or invalid classifier score')
        if i >= next_frame and score > threshold:
            count += 1
            next_frame = i + COOLDOWN
    return count


def feature_batches(frontend, pcm, size=128):
    batch = []
    for w in windows(frontend, pcm):
        batch.append(w)
        if len(batch) == size:
            yield np.asarray(batch, dtype=np.float32)
            batch = []
    if batch:
        yield np.asarray(batch, dtype=np.float32)


def require_fit_data(rows):
    for split in ('train', 'calibration'):
        subset = [r for r in rows if r['split'] == split]
        for phrase in PHRASES:
            require(any(r['role'] == 'positive' and r['transcript'] == phrase for r in subset),
                    f'{split}: missing {phrase}')
        for role in ('near_miss', 'ambient'):
            require(any(r['role'] == role for r in subset), f'{split}: missing {role}')


def model_class():
    # Reuse the existing classifier implementation; no competing Android frontend.
    from fit_nimmy import Classifier, ExportedClassifier
    return Classifier, ExportedClassifier


def optimize_epoch(model, optimizer, positive_bags, negative_bags, rng, batch=8):
    """MIL: positive clips need one high window; negative clips need none."""
    import torch
    import torch.nn.functional as F
    model.train()
    losses = []
    for _ in range(max(1, math.ceil(max(len(positive_bags), len(negative_bags)) / batch))):
        pos = rng.integers(len(positive_bags), size=batch)
        neg = rng.integers(len(negative_bags), size=batch)
        bags = [positive_bags[i] for i in pos] + [negative_bags[i] for i in neg]
        lengths = [len(b) for b in bags]
        logits = model(torch.from_numpy(np.concatenate(bags))).reshape(-1)
        maxima = torch.stack([v.max() for v in logits.split(lengths)])
        target = torch.tensor([1.] * batch + [0.] * batch)
        loss = F.binary_cross_entropy_with_logits(maxima, target)
        optimizer.zero_grad()
        loss.backward()
        optimizer.step()
        losses.append(float(loss.detach()))
    return float(np.mean(losses))


def train_bags(rows, frontend, rng, copies, max_bags):
    noise_rows = [r for r in rows if r['role'] == 'noise']
    require(len(noise_rows) <= 100 and all(r['seconds'] <= 30 for r in noise_rows),
            'Noise bank limit: 100 clips, 30 seconds each')
    noise = [pcm16(r['file']) for r in noise_rows]
    positive, negative = [], []
    for r in rows:
        if r['role'] == 'noise':
            continue
        pcm = pcm16(r['file'])
        for n in range(copies + 1 if r['role'] != 'ambient' else 1):
            x = augment(pcm, noise[int(rng.integers(len(noise)))] if noise else None, rng) if n else pcm
            if r['role'] == 'positive':
                positive.append(np.concatenate(list(feature_batches(frontend, x))))
            else:
                # Contiguous batches for long training negatives;
                # calibration and final evaluation always score every frame.
                for bag in feature_batches(frontend, x):
                    if len(negative) < max_bags:
                        negative.append(bag)
                    else:
                        raise ValueError('Training bag budget exceeded; reduce training corpus or raise --max-bags with RAM review')
            require(len(positive) <= max_bags, 'Positive training bag budget exceeded')
    require(positive and negative, 'Missing training classes')
    return positive, negative


def calibration_bags(rows, frontend, max_bags):
    result = []
    count = 0
    for r in rows:
        if r['role'] == 'noise':
            continue
        bags = []
        for b in feature_batches(frontend, pcm16(r['file'])):
            count += 1
            require(count <= max_bags, 'Calibration bag budget exceeded')
            bags.append(b)
        result.append((r, bags))
    return result


def calibrate(model, cached):
    import torch
    model.eval()
    with torch.inference_mode():
        scored = [(r, max(float(model(torch.from_numpy(b)).max()) for b in bags))
                  for r, bags in cached]
    # Conservative no-negative-event calibration; never consult final test scores.
    negative_max = max(s for r, s in scored if r['role'] != 'positive')
    threshold = float(np.nextafter(np.float32(negative_max), np.float32(np.inf)))
    recalls = {p: float(np.mean([s > threshold for r, s in scored
                                if r['role'] == 'positive' and r['transcript'] == p])) for p in PHRASES}
    return threshold, recalls


def ensure_private(run, audio_root):
    repo = Path(__file__).resolve().parents[2]
    for path in (run, audio_root):
        require(not Path(path).resolve().is_relative_to(repo), 'Keep data and generated artifacts outside repository')


def freeze(run, manifest, assets, model_path, extra):
    from frontend import ASSET_HASHES
    for name, digest in ASSET_HASHES.items():
        require(sha(assets / name) == digest, 'Frontend hash mismatch')
    write_once(run / 'frozen.json', dict(extra, manifest_sha256=sha(manifest),
               model_sha256=sha(model_path), frontend_sha256=ASSET_HASHES,
               contract={'input': [1, 16, 96], 'output': [1, 1], 'threshold': .5,
                         'cooldown_ms': 2500, 'opset': 13, 'ir': 7},
               pipeline_sha256=sha(Path(__file__)), target={'owner_min_trials': 100,
               'owner_recall_each_phrase': .9, 'ambient_min_hours': 8, 'ambient_max_events': 1,
               'near_miss_max_rate': .02, 'near_miss_min_trials': 100}))


def fit(args, rows):
    import torch
    import onnx
    from frontend import Frontend, session
    Classifier, ExportedClassifier = model_class()
    require_fit_data(rows)
    initial_manifest = sha(args.manifest)
    require(args.epochs > 0 and args.threads > 0 and args.augment_copies >= 0 and args.max_bags > 0, 'Invalid training limits')
    args.run.mkdir(parents=True, exist_ok=False)
    torch.set_num_threads(args.threads)
    torch.manual_seed(SEED)
    torch.use_deterministic_algorithms(True)
    rng = np.random.default_rng(SEED)
    frontend = Frontend(args.assets)
    model = Classifier(width=64, blocks=2, dropout=.1)
    opt = torch.optim.AdamW(model.parameters(), lr=.001)
    pos, neg = train_bags([r for r in rows if r['split'] == 'train'], frontend, rng,
                          args.augment_copies, args.max_bags)
    cached = calibration_bags([r for r in rows if r['split'] == 'calibration'], frontend, args.max_bags)
    history = []
    best = None
    for epoch in range(args.epochs):
        loss = optimize_epoch(model, opt, pos, neg, rng)
        shift, recall = calibrate(model, cached)
        quality = (min(recall.values()), sum(recall.values()))
        history.append(dict(epoch=epoch + 1, loss=loss, operating_logit=shift, recall=recall))
        print(json.dumps(history[-1]), flush=True)
        if best is None or quality > best[0]:
            best = (quality, shift, {k: v.detach().clone() for k, v in model.state_dict().items()}, epoch + 1)
    model.load_state_dict(best[2])
    exported = ExportedClassifier(model.eval(), best[1]).eval()
    path = args.run / 'nimmy.onnx'
    torch.onnx.export(exported, torch.zeros(1, 16, 96), str(path), input_names=['embeddings'],
                      output_names=['score'], opset_version=13, dynamo=False)
    graph = onnx.load(path)
    graph.ir_version = 7
    onnx.checker.check_model(graph)
    onnx.save(graph, path)
    ort = session(path)
    check_contract(ort)
    # Real calibration features, not random fixtures; fixed-size graph parity.
    cases = []
    for r in rows:
        if r['split'] != 'calibration' or r['role'] not in ('positive', 'near_miss'):
            continue
        for b in feature_batches(frontend, pcm16(r['file'])):
            cases.extend(b[::8])
            if len(cases) >= 130:
                break
        if len(cases) >= 130:
            break
    errors = []
    for w in cases[:130]:
        x = w[None].astype(np.float32)
        expected = float(exported(torch.from_numpy(x)).detach().item())
        actual = float(ort.run(['score'], {'embeddings': x})[0][0, 0])
        errors.append(abs(expected - actual))
        require(np.isfinite(actual) and (expected > .5) == (actual > .5), 'ONNX decision mismatch')
    require(len(errors) >= 2 and max(errors) <= 1e-4, 'ONNX parity failed')
    write_once(args.run / 'training.json', {'history': history, 'selected_epoch': best[3],
               'train_positive_bags': len(pos), 'train_negative_bags': len(neg),
               'seed': SEED, 'torch': torch.__version__, 'parity_cases': len(errors),
               'max_abs_error': max(errors), 'private_candidate_only': True})
    require(sha(args.manifest) == initial_manifest, 'Manifest changed during fit')
    audit(args.manifest, args.audio_root)
    freeze(args.run, args.manifest, args.assets, path, {'kind': 'new-private-candidate',
           'training_sha256': sha(args.run / 'training.json'), 'fresh_evaluation_done': False})


def check_contract(ort):
    inputs, outputs = ort.get_inputs(), ort.get_outputs()
    require(len(inputs) == len(outputs) == 1, 'Unexpected ONNX arity')
    require((inputs[0].name, inputs[0].type, inputs[0].shape) ==
            ('embeddings', 'tensor(float)', [1, 16, 96]), 'Wrong input contract')
    require((outputs[0].name, outputs[0].type, outputs[0].shape) ==
            ('score', 'tensor(float)', [1, 1]), 'Wrong output contract')


def summarize(trials):
    positive = [r for r in trials if r['role'] == 'positive']
    ambient = [r for r in trials if r['role'] == 'ambient']
    near = [r for r in trials if r['role'] == 'near_miss']
    def recall(group):
        return {'hits': sum(r['events'] > 0 for r in group), 'total': len(group),
                'recall': sum(r['events'] > 0 for r in group) / len(group) if group else None}
    owner = [r for r in positive if r['owner']]
    owner_phrases = {p: recall([r for r in owner if r['phrase'] == p]) for p in PHRASES}
    by_accent = {a: {p: recall([r for r in positive if r['accent'] == a and r['phrase'] == p])
                    for p in PHRASES} for a in sorted({r['accent'] for r in positive})}
    hours = sum(r['seconds'] for r in ambient) / 3600
    false = sum(r['events'] for r in ambient)
    near_rate = sum(r['events'] > 0 for r in near) / len(near) if near else None
    conditions = sorted({r['condition'] for r in ambient})
    # Personal acceptance requires representative OWNER environment streams, not
    # 8h of short corpus clips alone. Required categories are explicit attestations.
    personal = [r for r in ambient if r['source'] == 'personal-environment']
    personal_hours = sum(r['seconds'] for r in personal) / 3600
    personal_events = sum(r['events'] for r in personal)
    personal_conditions = {r['condition'] for r in personal}
    passes = (len(owner) >= 100 and all(v['total'] >= 50 and v['recall'] >= .9 for v in owner_phrases.values())
              and personal_hours >= 8 and personal_events <= 1 and
              {'conversation', 'music-tv', 'household'} <= personal_conditions and
              len(near) >= 100 and near_rate <= .02)
    return {'phrase_recall': {p: recall([r for r in positive if r['phrase'] == p]) for p in PHRASES},
            'owner_phrase_recall': owner_phrases, 'by_accent': by_accent,
            'by_condition': {c: {p: recall([r for r in positive if r['condition'] == c and r['phrase'] == p])
                                  for p in PHRASES} for c in sorted({r['condition'] for r in positive})},
            'ambient_by_source': {source: {'hours': sum(r['seconds'] for r in ambient if r['source'] == source) / 3600,
                                           'false_events': sum(r['events'] for r in ambient if r['source'] == source)}
                                  for source in sorted({r['source'] for r in ambient})},
            'near_miss_trials': len(near), 'near_miss_false_clip_rate': near_rate,
            'ambient_hours': hours, 'ambient_false_events': false,
            'ambient_false_events_per_hour': false / hours if hours else None,
            'ambient_conditions': conditions, 'personal_environment_hours': personal_hours,
            'personal_environment_false_events': personal_events,
            'personal_offline_gate_passed': bool(passes), 'physical_android_tested': False,
            'production_approved': False}


def evaluate(args, rows):
    from frontend import Frontend, session, ASSET_HASHES
    frozen = read_json(args.run / 'frozen.json')
    path = args.run / 'nimmy.onnx'
    require(frozen['manifest_sha256'] == sha(args.manifest) and frozen['model_sha256'] == sha(path),
            'Frozen data/model changed')
    require(frozen['pipeline_sha256'] == sha(Path(__file__)) and frozen['frontend_sha256'] == ASSET_HASHES,
            'Frozen pipeline changed')
    require(not (args.run / 'evaluation.json').exists(), 'Holdout was already evaluated')
    if frozen['kind'] == 'new-private-candidate':
        require(frozen['training_sha256'] == sha(args.run / 'training.json'), 'Training evidence changed')
    frontend = Frontend(args.assets)
    ort = session(path)
    check_contract(ort)
    trials = []
    # Mark attempted before scoring so an interrupted run cannot be silently retried.
    write_once(args.run / 'evaluation.started.json', {'frozen_sha256': sha(args.run / 'frozen.json')})
    for r in rows:
        if r['split'] != 'test' or r['role'] == 'noise':
            continue
        scores = (float(ort.run(['score'], {'embeddings': w[None]})[0][0, 0])
                  for w in windows(frontend, pcm16(r['file'])))
        count = events(scores)
        trials.append({k: r[k] for k in ('id', 'role', 'owner', 'accent', 'condition', 'source', 'seconds')} |
                      {'phrase': r['transcript'] if r['role'] == 'positive' else None, 'events': count})
    require(trials, 'No held-out recordings')
    require(sha(args.manifest) == frozen['manifest_sha256'] and sha(path) == frozen['model_sha256'],
            'Data or model changed during evaluation')
    audit(args.manifest, args.audio_root)
    report = summarize(trials) | {'model_sha256': sha(path), 'manifest_sha256': sha(args.manifest),
             'frozen_sha256': sha(args.run / 'frozen.json'), 'trials': trials,
             'protocol': '26-frame silent prime, source frames and 6-frame tail; strict >.5; cooldown 32 frames; reset per source; source hours only'}
    write_once(args.run / 'evaluation.json', report)
    print(json.dumps({k: v for k, v in report.items() if k != 'trials'}, indent=2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', choices=['audit', 'fit', 'freeze-baseline', 'evaluate'])
    parser.add_argument('--manifest', type=Path, required=True)
    parser.add_argument('--audio-root', type=Path, required=True)
    parser.add_argument('--run', type=Path, required=True)
    parser.add_argument('--assets', type=Path, default=ASSETS)
    parser.add_argument('--epochs', type=int, default=8)
    parser.add_argument('--threads', type=int, default=2)
    parser.add_argument('--augment-copies', type=int, default=2)
    parser.add_argument('--max-bags', type=int, default=600)
    args = parser.parse_args()
    ensure_private(args.run, args.audio_root)
    ensure_private(args.manifest, args.audio_root)
    rows = audit(args.manifest, args.audio_root)
    if args.command == 'audit':
        print(json.dumps({'records': len(rows), 'groups': {f'{s}/{r}': sum(x['split'] == s and x['role'] == r for x in rows)
               for s in SPLITS for r in ROLES}, 'manifest_sha256': sha(args.manifest)}, indent=2))
    elif args.command == 'fit':
        fit(args, rows)
    elif args.command == 'freeze-baseline':
        import shutil
        model = args.assets / 'wakeword/nimmy.onnx'
        require(sha(model) == V3_SHA, 'Not the documented v3 model')
        args.run.mkdir(parents=True, exist_ok=False)
        shutil.copyfile(model, args.run / 'nimmy.onnx')
        freeze(args.run, args.manifest, args.assets, args.run / 'nimmy.onnx', {'kind': 'v3-baseline'})
    else:
        evaluate(args, rows)


if __name__ == '__main__':
    main()
