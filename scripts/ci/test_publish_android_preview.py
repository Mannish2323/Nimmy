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
    payload = b'fixture APK'
    archive = bundle(payload)
    manifest.update(apk_size_bytes=len(payload), apk_sha256=hashlib.sha256(payload).hexdigest(),
                    zip_size_bytes=len(archive), zip_sha256=hashlib.sha256(archive).hexdigest())
    run = dict(id=manifest['workflow_run'], run_attempt=manifest['run_attempt'], status='completed',
               conclusion='success', path='.github/workflows/android-primary.yml',
               head_sha=manifest['source_commit'], repository={'full_name': publisher.REPOSITORY},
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
            self.assertEqual(target.stat().st_size, MANIFEST['apk_size_bytes'])
            self.assertEqual(publisher.digest(target), MANIFEST['apk_sha256'])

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

    def test_publish_draft_resume_and_read_only_rerun(self):
        manifest, payload, archive, run, artifact = fixture()
        state = {'release': None, 'tag': None, 'files': {}, 'writes': [], 'downloaded': False, 'api': []}

        def api(endpoint, allow_missing=False):
            state['api'].append(endpoint)
            if '/releases?' in endpoint:
                return [copy.deepcopy(state['release'])] if state['release'] else []
            if '/git/ref/tags/' in endpoint:
                return {'object': {'type': 'commit', 'sha': state['tag']}} if state['tag'] else None
            if '/attempts/' in endpoint:
                return run
            if '/actions/artifacts/' in endpoint:
                return artifact
            self.fail('Unexpected API read: ' + endpoint)

        def command(*args, output=None):
            if args[:2] == ('git', 'rev-parse'):
                return CURRENT if args[2] == 'HEAD' else manifest['mobile_tree']
            if args[:2] == ('gh', 'api'):
                output.write(archive)
                return None
            self.assertEqual(args[:2], ('gh', 'release'))
            operation = args[2]
            if operation == 'create':
                state['writes'].append('create')
                self.assertIn('--draft', args)
                self.assertIn('--prerelease', args)
                self.assertIn('--latest=false', args)
                state['release'] = dict(target_commitish=CURRENT, tag_name=manifest['tag'], draft=True,
                                        prerelease=True, assets=[], html_url='https://github.com/Mannish2323/Nimmy/releases/tag/' + manifest['tag'])
            elif operation == 'upload':
                state['writes'].append('upload')
                path = Path(args[4])
                data = path.read_bytes()
                self.assertNotIn(path.name, state['files'])
                state['files'][path.name] = data
                state['release']['assets'].append({'name': path.name, 'state': 'uploaded', 'size': len(data),
                                                   'digest': 'sha256:' + hashlib.sha256(data).hexdigest()})
            elif operation == 'download':
                destination = Path(args[args.index('--dir') + 1])
                names = [args[args.index('--pattern') + 1]] if '--pattern' in args else list(state['files'])
                for name in names:
                    (destination / name).write_bytes(state['files'][name])
                state['downloaded'] = True
            elif operation == 'edit':
                state['writes'].append('publish')
                self.assertTrue(state['downloaded'])
                self.assertEqual(len(state['files']), 3)
                state['release']['draft'] = False
                state['tag'] = CURRENT
            else:
                self.fail('Unexpected release operation: ' + operation)
            return ''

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
            state['writes'].clear()
            state['api'].clear()
            publisher.main()
            self.assertEqual(state['writes'], [])
            self.assertFalse(any('/actions/' in endpoint for endpoint in state['api']))
            # Recover a partial draft whose Git tag has not been created yet.
            state['release']['draft'] = True
            state['tag'] = None
            state['release']['assets'] = [item for item in state['release']['assets']
                                          if item['name'] != manifest['apk_file_name']]
            del state['files'][manifest['apk_file_name']]
            publisher.main()
            self.assertEqual(state['writes'], ['upload', 'publish'])


if __name__ == '__main__':
    unittest.main(verbosity=2)
