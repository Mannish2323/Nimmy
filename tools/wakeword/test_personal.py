"""Host tests use generated tones / toy embeddings only; not speech evidence."""
import json
from pathlib import Path
import numpy as np
import pytest
import soundfile as sf

import personal as p


def make_row(root, n, **overrides):
    path = root / f'{n}.wav'
    sf.write(path, np.full(8000, n + 1, dtype=np.int16), 16000, subtype='PCM_16')
    row = dict(path=path.name, sha256=p.sha(path), split='train', role='positive',
               source='consented-recording', source_id=str(n), license='consented-private',
               permission_ref='local-consent-receipt', group=f'g{n}', speaker=f's{n}',
               accent='en-IN', condition='quiet', transcript='Nimmy', owner=False, reviewed=True)
    return row | overrides


def audit_rows(root, rows):
    f = root / 'manifest.jsonl'
    f.write_text(''.join(json.dumps(r) + '\n' for r in rows))
    return p.audit(f, root)


def test_split_and_owner_sessions(tmp_path):
    a = make_row(tmp_path, 1, owner=True, speaker='owner')
    b = make_row(tmp_path, 2, owner=True, speaker='owner', split='test')
    assert len(audit_rows(tmp_path, [a, b])) == 2
    with pytest.raises(ValueError, match='Session/source leakage'):
        audit_rows(tmp_path, [a, b | {'group': a['group']}])
    with pytest.raises(ValueError, match='Speaker leakage'):
        audit_rows(tmp_path, [a | {'owner': False, 'speaker': 'same'},
                              b | {'owner': False, 'speaker': 'same'}])


@pytest.mark.parametrize('change,message', [({'license': 'unknown'}, 'license'),
    ({'reviewed': False}, 'review'), ({'sha256': 'x'}, 'Hash mismatch'),
    ({'role': 'near_miss'}, 'Target in negative'), ({'split': 'test', 'role': 'noise', 'transcript': 'noise'}, 'train-only'),
    ({'source': 'ai4bharat/Svarah'}, 'Svarah reserved')])
def test_reject_bad_manifest(tmp_path, change, message):
    row = make_row(tmp_path, 1) | change
    with pytest.raises(ValueError, match=message):
        audit_rows(tmp_path, [row])


def test_duplicate_and_escape(tmp_path):
    row = make_row(tmp_path, 1)
    with pytest.raises(ValueError, match='duplicate audio'):
        audit_rows(tmp_path, [row, row | {'source_id': '2'}])
    with pytest.raises(ValueError, match='relative'):
        audit_rows(tmp_path, [row | {'path': str(tmp_path / row['path'])}])


def test_pcm_augmentation(tmp_path):
    path = tmp_path / 'stereo.wav'
    sf.write(path, np.ones((8000, 2), dtype=np.float32) * .2, 8000)
    x = p.pcm16(path)
    assert x.shape == (16000,) and x.dtype == np.int16
    noise = np.arange(500, dtype=np.int16)
    a = p.augment(x, noise, np.random.default_rng(10))
    b = p.augment(x, noise, np.random.default_rng(10))
    assert a.dtype == np.int16 and np.array_equal(a, b)
    assert not np.array_equal(a, x)


def test_strict_threshold_and_cooldown():
    assert p.events([.5] * 100) == 0
    assert p.events([.6] * 65) == 3
    assert p.events([.6] + [.1] * 30 + [.6, .6]) == 2
    with pytest.raises(ValueError, match='Non-finite'):
        p.events([float('nan')])


def test_stream_frame_geometry():
    class FakeFrontend:
        def reset(self):
            self.n = 0
        def frame(self, pcm):
            assert pcm.shape == (1280,) and pcm.dtype == np.int16
            self.n += 1
            return np.full((16, 96), self.n, dtype=np.float32), self.n >= 25
    out = list(p.windows(FakeFrontend(), np.zeros(1281, dtype=np.int16)))
    assert len(out) == 8 and out[0][0, 0] == 27 and out[-1][0, 0] == 34


def test_personal_gate_not_corpus_hours():
    positives = [dict(role='positive', phrase=phrase, owner=True, accent='en-IN', condition='quiet', events=1)
                 for phrase in p.PHRASES for _ in range(50)]
    near = [dict(role='near_miss', events=0) for _ in range(100)]
    ambient = [dict(role='ambient', condition=c, source='personal-environment', seconds=9600, events=0)
               for c in ('conversation', 'music-tv', 'household')]
    report = p.summarize(positives + near + ambient)
    assert report['personal_offline_gate_passed'] and not report['production_approved']
    for row in ambient:
        row['source'] = 'public-corpus'
    assert not p.summarize(positives + near + ambient)['personal_offline_gate_passed']
    assert p.summarize([])['owner_phrase_recall']['Nimmy']['recall'] is None


def test_real_optimizer_step_on_toy_features():
    import torch
    torch.manual_seed(1)
    torch.set_num_threads(1)
    rng = np.random.default_rng(2)
    model = torch.nn.Sequential(torch.nn.Flatten(), torch.nn.Linear(1536, 1))
    opt = torch.optim.AdamW(model.parameters(), lr=.01)
    pos = [np.ones((2, 16, 96), dtype=np.float32)] * 8
    neg = [np.zeros((2, 16, 96), dtype=np.float32)] * 8
    before = model[1].weight.detach().clone()
    loss = p.optimize_epoch(model, opt, pos, neg, rng)
    assert np.isfinite(loss) and not torch.equal(before, model[1].weight)


def test_librispeech_import_requires_review(tmp_path):
    from personal_manifest import librispeech, from_csv
    import argparse
    import csv
    corpus = tmp_path / 'train-clean-100/1/2'
    corpus.mkdir(parents=True)
    (corpus / '1-2.trans.txt').write_text('1-2-0000 HELLO FRIEND\n1-2-0001 HEY NIMMY\n')
    sf.write(corpus / '1-2-0000.flac', np.ones(8000, dtype=np.int16), 16000)
    csv_path = tmp_path / 'review.csv'
    librispeech(argparse.Namespace(audio_root=tmp_path, corpus='train-clean-100', output=csv_path, limit=100))
    with csv_path.open() as f:
        reader = csv.DictReader(f)
        fields, rows = reader.fieldnames, list(reader)
    assert len(rows) == 1 and rows[0]['reviewed'] == 'false'
    args = argparse.Namespace(csv=csv_path, audio_root=tmp_path, output=tmp_path / 'manifest.jsonl')
    with pytest.raises(ValueError, match='review'):
        from_csv(args)
    rows[0]['reviewed'] = 'true'
    with csv_path.open('w') as f:
        writer = csv.DictWriter(f, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)
    from_csv(args)
    assert len(p.audit(args.output, tmp_path)) == 1
