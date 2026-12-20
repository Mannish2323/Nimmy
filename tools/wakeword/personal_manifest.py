#!/usr/bin/env python3
"""Prepare local, reviewed manifests and explicitly record individual phrase clips."""
import argparse
import csv
import json
from pathlib import Path
import re
import uuid

from personal import PHRASES, ROLES, SPLITS, sha, require, audit, ensure_private

FIELDS = ('path', 'split', 'role', 'transcript', 'speaker', 'group', 'accent',
          'condition', 'source', 'source_id', 'license', 'permission_ref', 'owner', 'reviewed')


def from_csv(args):
    ensure_private(args.output, args.audio_root)
    ensure_private(args.csv, args.audio_root)
    rows = []
    with args.csv.open(newline='') as f:
        reader = csv.DictReader(f)
        require(set(FIELDS) <= set(reader.fieldnames or []), 'Missing CSV headers')
        for row in reader:
            r = {k: row[k].strip() for k in FIELDS}
            for flag in ('owner', 'reviewed'):
                require(r[flag] in ('true', 'false'), 'Boolean fields must be true or false')
                r[flag] = r[flag] == 'true'
            root = args.audio_root.resolve()
            path = (root / r['path']).resolve()
            require(not Path(r['path']).is_absolute() and path.is_relative_to(root), 'Invalid audio path')
            r['sha256'] = sha(path)
            rows.append(r)
    # Validate in a temporary file, then exclusively write the manifest.
    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        trial = Path(tmp) / 'manifest.jsonl'
        contents = ''.join(json.dumps(r, ensure_ascii=False) + '\n' for r in rows)
        trial.write_text(contents)
        audit(trial, args.audio_root)
        with args.output.open('x') as f:
            f.write(contents)
    print(f'Validated {len(rows)} recordings; manifest saved locally')


def librispeech(args):
    """Generate review CSV from the official extracted train-clean-100 corpus."""
    ensure_private(args.output, args.audio_root)
    root = args.audio_root.resolve()
    corpus = (root / args.corpus).resolve()
    require(corpus.is_relative_to(root) and corpus.name == 'train-clean-100', 'Expected official train-clean-100 directory')
    rows = []
    require(args.limit > 0, 'Limit must be positive')
    for trans in sorted(corpus.glob('*/*/*.trans.txt')):
        for line in trans.read_text().splitlines():
            sid, text = line.split(' ', 1)
            require(re.fullmatch(r'\d+-\d+-\d+', sid) is not None, 'Unexpected LibriSpeech ID')
            if re.search(r'\bnimmy\b', text, re.I):
                continue
            audio = trans.parent / f'{sid}.flac'
            require(audio.is_file(), f'Missing audio {sid}')
            speaker = sid.split('-')[0]
            rows.append(dict(path=str(audio.relative_to(root)), split='train', role='ambient',
                             transcript=text, speaker=f'librispeech-{speaker}', group=f'librispeech-{speaker}',
                             accent='unclassified', condition='read-speech', source='LibriSpeech/train-clean-100',
                             source_id=sid, license='CC-BY-4.0', permission_ref='https://www.openslr.org/12',
                             owner='false', reviewed='false'))
            if len(rows) >= args.limit:
                break
        if len(rows) >= args.limit:
            break
    require(rows, 'No corpus recordings found')
    with args.output.open('x', newline='') as f:
        writer = csv.DictWriter(f, fieldnames=FIELDS)
        writer.writeheader()
        writer.writerows(rows)
    print(f'Generated {len(rows)} review rows. Listen and verify target-free audio, then mark reviewed=true.')


def record(args):
    """Explicit, single recording only. No background microphone or upload."""
    ensure_private(args.csv, args.audio_root)
    require(args.consent_ref.strip() and args.speaker.strip() and args.group.strip(), 'Consent and pseudonyms required')
    require(args.role in ('positive', 'near_miss'), 'Record phrase trials only; import long ambient audio separately')
    require(args.role != 'positive' or args.transcript in PHRASES, 'Invalid phrase')
    require(args.role != 'near_miss' or not re.search(r'\bnimmy\b', args.transcript, re.I), 'Wake phrase in negative')
    require(.5 <= args.seconds <= 5, 'Record between 0.5 and 5 seconds')
    import sounddevice as sd
    import soundfile as sf
    root = args.audio_root.resolve()
    root.mkdir(parents=True, exist_ok=True)
    args.csv.parent.mkdir(parents=True, exist_ok=True)
    print(f'Recording prompt: {args.transcript!r} ({args.seconds}s). Recording will be stored locally.')
    require(input('Type RECORD to start the microphone: ').strip() == 'RECORD', 'Recording cancelled')
    audio = sd.rec(round(16000 * args.seconds), samplerate=16000, channels=1, dtype='int16', device=args.device)
    sd.wait()
    ident = uuid.uuid4().hex
    path = root / f'{ident}.wav'
    sf.write(path, audio, 16000, subtype='PCM_16')
    print('Listen to the recording before marking reviewed=true in the CSV.')
    row = dict(path=path.name, split=args.split, role=args.role, transcript=args.transcript,
               speaker=args.speaker, group=args.group, accent=args.accent, condition=args.condition,
               source='consented-recording', source_id=ident, license='consented-private',
               permission_ref=args.consent_ref, owner=str(args.speaker == 'owner').lower(), reviewed='false')
    if args.csv.exists():
        with args.csv.open(newline='') as f:
            require(csv.DictReader(f).fieldnames == list(FIELDS), 'Recording CSV header mismatch')
    with args.csv.open('a', newline='') as f:
        writer = csv.DictWriter(f, fieldnames=FIELDS)
        if f.tell() == 0:
            writer.writeheader()
        writer.writerow(row)
    print(f'Saved local clip {path.name}')


def main():
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest='command', required=True)
    c = sub.add_parser('from-csv')
    c.add_argument('--csv', type=Path, required=True)
    c.add_argument('--audio-root', type=Path, required=True)
    c.add_argument('--output', type=Path, required=True)
    c.set_defaults(func=from_csv)
    c = sub.add_parser('librispeech-review')
    c.add_argument('--audio-root', type=Path, required=True)
    c.add_argument('--corpus', required=True)
    c.add_argument('--output', type=Path, required=True)
    c.add_argument('--limit', type=int, default=200)
    c.set_defaults(func=librispeech)
    c = sub.add_parser('record')
    c.add_argument('--csv', type=Path, required=True)
    c.add_argument('--audio-root', type=Path, required=True)
    c.add_argument('--split', choices=SPLITS, required=True)
    c.add_argument('--role', choices=ROLES, required=True)
    for key in ('transcript', 'speaker', 'group', 'accent', 'condition', 'consent-ref'):
        c.add_argument('--' + key, required=True)
    c.add_argument('--seconds', type=float, default=3)
    c.add_argument('--device', type=int)
    c.set_defaults(func=record)
    args = p.parse_args()
    args.func(args)


if __name__ == '__main__':
    main()
