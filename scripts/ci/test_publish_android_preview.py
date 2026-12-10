import copy
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit
import zipfile

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('publisher', ROOT / 'scripts/ci/publish_android_preview.py')
publisher = importlib.util.module_from_spec(spec)
spec.loader.exec_module(publisher)
MANIFEST = json.loads((ROOT / 'releases/android-preview.json').read_text())
INSPECTION = json.loads((ROOT / MANIFEST['inspection_path']).read_text())
CURRENT = '5bb69e8e59e562b0a64173837023eb946364150c'


def bundle(data=b'fixture APK', name='app-debug.apk'):
    stream = io.BytesIO()
    with zipfile.ZipFile(stream, 'w') as archive:
        archive.writestr(name, data)
    return stream.getvalue()


def fixture():
    manifest = copy.deepcopy(MANIFEST)
    # Legacy release recovery must remain valid after the current manifest moves
    # to a newer preview. It is an APK-shaped ZIP without trained model assets.
    manifest['schema_version'] = 1
    manifest.pop('wake_word', None)
    payload = bundle(b'fixture manifest', name='AndroidManifest.xml')
    archive = bundle(payload)
    manifest.update(apk_size_bytes=len(payload), apk_sha256=hashlib.sha256(payload).hexdigest(),
                    zip_size_bytes=len(archive), zip_sha256=hashlib.sha256(archive).hexdigest())
    run = dict(id=manifest['workflow_run'], run_attempt=manifest['run_attempt'], status='completed',
               conclusion='success', path='.github/workflows/android-primary.yml',
               head_sha=manifest['source_commit'], event='push', head_branch='main',
               repository={'full_name': publisher.REPOSITORY},
               head_repository={'full_name': publisher.REPOSITORY})
    artifact = dict(id=manifest['artifact_id'], name=manifest['artifact_name'], expired=False,
                    workflow_run={'id': manifest['workflow_run'], 'head_sha': manifest['source_commit']},
                    size_in_bytes=len(archive), digest='sha256:' + manifest['zip_sha256'])
    return manifest, payload, archive, run, artifact


class ReleaseValidation(unittest.TestCase):
    def test_real_manifest_and_archive(self):
        publisher.validate_manifest(MANIFEST)
        publisher.validate_inspection(MANIFEST, INSPECTION)
        archive = os.environ.get('NIMMY_APK_ARTIFACT_ZIP')
        if not archive:
            self.skipTest('Set NIMMY_APK_ARTIFACT_ZIP to verify the real downloaded artifact')
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / MANIFEST['apk_file_name']
            publisher.extract_verified_apk(MANIFEST, Path(archive), target)
            publisher.validate_bundled_wake(MANIFEST, target)
            self.assertEqual(target.stat().st_size, MANIFEST['apk_size_bytes'])
            self.assertEqual(publisher.digest(target), MANIFEST['apk_sha256'])

    def test_trained_wake_release_requires_actual_matching_apk_assets(self):
        metadata = dict(schemaVersion=1, modelVersion='nimmy-test-1', experimental=True,
                        sampleRate=16000, frameSamples=1280, warmupFrames=25, cooldownMs=2500,
                        inputShape=[1, 16, 96], outputShape=[1, 1], threshold=0.5,
                        phrases=['Hey Nimmy', 'Nimmy'],
                        evaluation={'experimental_integration_gate': {'passed': True}})
        assets = {'wakeword/nimmy.onnx': b'classifier fixture',
                  'melspectrogram.onnx': b'mel fixture', 'embedding_model.onnx': b'embedding fixture',
                  'wakeword/nimmy.golden.json': b'{"fixture":true}'}
        metadata['assets'] = {name: hashlib.sha256(data).hexdigest() for name, data in assets.items()}
        assets['wakeword/nimmy.metadata.json'] = json.dumps(metadata).encode()
        wake = dict(trained=True, experimental=True, real_device_tested=False,
                    activation_scope='foreground_owner_unlocked', model_version=metadata['modelVersion'],
                    assets_sha256={name: hashlib.sha256(data).hexdigest() for name, data in assets.items()})
        manifest = dict(MANIFEST, schema_version=2, wake_word=wake)
        publisher.validate_manifest(manifest)

        def write_apk(path, content):
            with zipfile.ZipFile(path, 'w') as archive:
                for name, data in content.items():
                    archive.writestr('assets/' + name, data)

        with tempfile.TemporaryDirectory() as directory:
            apk = Path(directory) / 'fixture.apk'
            write_apk(apk, assets)
            publisher.validate_bundled_wake(manifest, apk)
            write_apk(apk, dict(assets, **{'wakeword/nimmy.onnx': b'changed weights'}))
            with self.assertRaisesRegex(RuntimeError, 'digest mismatch'):
                publisher.validate_bundled_wake(manifest, apk)
            write_apk(apk, {name: data for name, data in assets.items() if name != 'wakeword/nimmy.onnx'})
            with self.assertRaisesRegex(RuntimeError, 'Missing or duplicate'):
                publisher.validate_bundled_wake(manifest, apk)
            metadata['inputShape'] = [1, 8, 96]
            assets['wakeword/nimmy.metadata.json'] = json.dumps(metadata).encode()
            wake['assets_sha256']['wakeword/nimmy.metadata.json'] = hashlib.sha256(
                assets['wakeword/nimmy.metadata.json']).hexdigest()
            write_apk(apk, assets)
            with self.assertRaisesRegex(RuntimeError, 'contract differs'):
                publisher.validate_bundled_wake(manifest, apk)
            metadata['inputShape'] = [1, 16, 96]
            metadata['evaluation']['experimental_integration_gate']['passed'] = False
            assets['wakeword/nimmy.metadata.json'] = json.dumps(metadata).encode()
            wake['assets_sha256']['wakeword/nimmy.metadata.json'] = hashlib.sha256(
                assets['wakeword/nimmy.metadata.json']).hexdigest()
            write_apk(apk, assets)
            with self.assertRaisesRegex(RuntimeError, 'quality gate'):
                publisher.validate_bundled_wake(manifest, apk)

    def test_trained_preview_cannot_claim_real_device_acceptance(self):
        manifest = dict(MANIFEST, schema_version=2, wake_word={
            'trained': True, 'experimental': False, 'real_device_tested': True})
        with self.assertRaisesRegex(RuntimeError, 'device-untested status'):
            publisher.validate_manifest(manifest)

    def test_schema_one_cannot_hide_a_bundled_trained_model(self):
        manifest, payload, _, _, _ = fixture()
        with tempfile.TemporaryDirectory() as directory:
            apk = Path(directory) / 'fixture.apk'
            apk.write_bytes(payload)
            publisher.validate_bundled_wake(manifest, apk)
            for name in ('nimmy.onnx', 'nimmy.metadata.json', 'nimmy.golden.json'):
                apk.write_bytes(bundle(b'present', name='assets/wakeword/' + name))
                with self.subTest(name=name), self.assertRaisesRegex(RuntimeError, 'schema 2'):
                    publisher.validate_bundled_wake(manifest, apk)

    def test_trained_preview_rejects_pull_request_checkout_provenance(self):
        manifest, _, _, run, artifact = fixture()
        manifest['schema_version'] = 2
        publisher.validate_source(manifest, run, artifact)
        for update in ({'event': 'pull_request'}, {'event': 'pull_request_target'},
                       {'head_branch': 'unreviewed-branch'}):
            with self.subTest(update=update), self.assertRaisesRegex(RuntimeError, 'trusted branch'):
                publisher.validate_source(manifest, dict(run, **update), artifact)

    def test_rejects_metadata_that_does_not_match_inspected_apk(self):
        for update in ({'version_name': '2.0.0'}, {'min_sdk': 23}, {'certificate_sha256': '0' * 64}):
            with self.subTest(update=update), self.assertRaises(RuntimeError):
                publisher.validate_inspection(dict(MANIFEST, **update), INSPECTION)

    def test_rejects_failed_run_wrong_source_and_foreign_repository(self):
        manifest, _, _, run, artifact = fixture()
        publisher.validate_source(manifest, run, artifact)
        for update in ({'conclusion': 'failure'}, {'head_sha': '0' * 40},
                       {'head_repository': {'full_name': 'untrusted/fork'}}):
            with self.subTest(update=update), self.assertRaises(RuntimeError):
                publisher.validate_source(manifest, dict(run, **update), artifact)

    def test_rejects_expired_wrong_artifact_and_digest(self):
        manifest, _, _, run, artifact = fixture()
        for update in ({'expired': True}, {'id': 1}, {'digest': 'sha256:' + '0' * 64},
                       {'size_in_bytes': 1}):
            with self.subTest(update=update), self.assertRaises(RuntimeError):
                publisher.validate_source(manifest, run, dict(artifact, **update))

    def test_rejects_corrupt_archive_and_unexpected_member(self):
        manifest, _, archive, _, _ = fixture()
        with tempfile.TemporaryDirectory() as directory:
            path, target = Path(directory) / 'source.zip', Path(directory) / 'output.apk'
            path.write_bytes(archive[:-1] + bytes([archive[-1] ^ 1]))
            with self.assertRaisesRegex(RuntimeError, 'ZIP digest'):
                publisher.extract_verified_apk(manifest, path, target)
            unsafe = bundle(name='../output.apk')
            path.write_bytes(unsafe)
            manifest.update(zip_size_bytes=len(unsafe), zip_sha256=hashlib.sha256(unsafe).hexdigest())
            with self.assertRaisesRegex(RuntimeError, 'exactly app-debug.apk'):
                publisher.extract_verified_apk(manifest, path, target)
            self.assertFalse(target.exists())

    def test_rejects_wrong_apk_digest(self):
        manifest, _, archive, _, _ = fixture()
        manifest['apk_sha256'] = '0' * 64
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'source.zip'
            path.write_bytes(archive)
            with self.assertRaisesRegex(RuntimeError, 'APK digest'):
                publisher.extract_verified_apk(manifest, path, Path(directory) / 'output.apk')

    def test_pr_event_is_rejected_before_network_or_mutation(self):
        with patch.dict(os.environ, {'GITHUB_REPOSITORY': publisher.REPOSITORY,
                                     'GITHUB_EVENT_NAME': 'pull_request'}), patch.object(publisher, 'api') as api:
            with self.assertRaisesRegex(RuntimeError, 'PR events'):
                publisher.main()
            api.assert_not_called()

    def test_create_response_id_works_before_collection_is_visible_and_resumes_existing_draft(self):
        manifest, payload, archive, run, artifact = fixture()
        state = {'release': None, 'tag': None, 'files': {}, 'writes': [], 'downloads': set(), 'api': [],
                 'collection_visible': False, 'next_asset_id': 1000, 'current': CURRENT}

        def api(endpoint, allow_missing=False, *, method='GET', data=None):
            state['api'].append(endpoint)
            if endpoint.endswith('/releases') and method == 'POST':
                state['writes'].append('create')
                self.assertTrue(data['draft'])
                self.assertTrue(data['prerelease'])
                self.assertEqual(data['make_latest'], 'false')
                self.assertEqual(data['target_commitish'], CURRENT)
                state['release'] = dict(id=476411297, target_commitish=data['target_commitish'],
                                        tag_name=data['tag_name'], draft=True, prerelease=True, assets=[],
                                        html_url='https://github.com/Mannish2323/Nimmy/releases/tag/' + manifest['tag'])
                return copy.deepcopy(state['release'])
            if '/releases?' in endpoint:
                # A just-created draft is deliberately not yet visible here.
                return [copy.deepcopy(state['release'])] if state['collection_visible'] else []
            if endpoint.endswith('/releases/476411297'):
                if method == 'PATCH':
                    state['writes'].append('publish')
                    self.assertEqual(state['downloads'], set(state['files']))
                    self.assertEqual(len(state['files']), 3)
                    self.assertEqual(data, {'draft': False, 'prerelease': True, 'make_latest': 'false'})
                    state['release']['draft'] = False
                    state['tag'] = state['release']['target_commitish']
                return copy.deepcopy(state['release'])
            if '/git/ref/tags/' in endpoint:
                return {'object': {'type': 'commit', 'sha': state['tag']}} if state['tag'] else None
            if '/attempts/' in endpoint:
                return run
            if '/actions/artifacts/' in endpoint:
                return artifact
            self.fail('Unexpected API read: ' + endpoint)

        def command(*args, output=None):
            if args[:2] == ('git', 'rev-parse'):
                return state['current'] if args[2] == 'HEAD' else manifest['mobile_tree']
            self.assertEqual(args[:2], ('gh', 'api'))
            endpoint = args[2]
            if '/actions/artifacts/' in endpoint:
                output.write(archive)
                return None
            if endpoint.startswith('https://uploads.github.com/'):
                state['writes'].append('upload')
                path = Path(args[args.index('--input') + 1])
                url = urlsplit(endpoint)
                self.assertEqual(url.hostname, 'uploads.github.com')
                self.assertEqual(url.path, '/repos/Mannish2323/Nimmy/releases/476411297/assets')
                self.assertEqual(parse_qs(url.query), {'name': [path.name]})
                self.assertEqual(args[args.index('--method') + 1], 'POST')
                data = path.read_bytes()
                self.assertNotIn(path.name, state['files'])
                state['files'][path.name] = data
                state['next_asset_id'] += 1
                asset = {'id': state['next_asset_id'], 'name': path.name, 'state': 'uploaded', 'size': len(data),
                         'digest': 'sha256:' + hashlib.sha256(data).hexdigest()}
                state['release']['assets'].append(asset)
                return json.dumps(asset)
            if '/releases/assets/' in endpoint:
                self.assertIn('Accept: application/octet-stream', args)
                asset_id = int(endpoint.rsplit('/', 1)[1])
                asset = next(item for item in state['release']['assets'] if item['id'] == asset_id)
                output.write(state['files'][asset['name']])
                state['downloads'].add(asset['name'])
                return None
            self.fail('Unexpected API operation: ' + endpoint)

        environment = {'GITHUB_REPOSITORY': publisher.REPOSITORY, 'GITHUB_EVENT_NAME': 'push',
                       'GITHUB_REF': 'refs/heads/codex/nimmy-foundation-roadmap', 'GITHUB_SHA': CURRENT,
                       'GITHUB_STEP_SUMMARY': ''}
        inspection = dict(INSPECTION, size_bytes=manifest['apk_size_bytes'], sha256=manifest['apk_sha256'])
        with patch.dict(os.environ, environment), patch.object(publisher, 'api', side_effect=api), \
             patch.object(publisher, 'command', side_effect=command), \
             patch.object(Path, 'read_text', side_effect=[json.dumps(manifest), json.dumps(inspection),
                                                        json.dumps(manifest), json.dumps(inspection),
                                                        json.dumps(manifest), json.dumps(inspection)]), \
             patch('sys.stdout', new_callable=io.StringIO):
            publisher.main()
            self.assertEqual(state['writes'], ['create', 'upload', 'upload', 'upload', 'publish'])
            self.assertEqual(state['files'][manifest['apk_file_name']], payload)
            self.assertEqual(sum('/releases?' in endpoint for endpoint in state['api']), 1)
            state['collection_visible'] = True
            state['writes'].clear()
            state['api'].clear()
            publisher.main()
            self.assertEqual(state['writes'], [])
            self.assertFalse(any('/actions/' in endpoint for endpoint in state['api']))
            # Recover a partial draft whose Git tag has not been created yet.
            state['release']['draft'] = True
            state['tag'] = None
            state['downloads'].clear()
            state['release']['assets'] = [item for item in state['release']['assets']
                                          if item['name'] != manifest['apk_file_name']]
            del state['files'][manifest['apk_file_name']]
            # A later delivery commit resumes the same draft and original target.
            state['current'] = 'f' * 40
            os.environ['GITHUB_SHA'] = state['current']
            publisher.main()
            self.assertEqual(state['writes'], ['upload', 'publish'])
            self.assertEqual(state['release']['target_commitish'], CURRENT)
            self.assertEqual(state['tag'], CURRENT)

    def test_missing_creation_response_fails_explicitly(self):
        with self.assertRaisesRegex(RuntimeError, 'did not return a release ID'):
            publisher.release_endpoint('repos/Mannish2323/Nimmy', None)


if __name__ == '__main__':
    unittest.main(verbosity=2)
