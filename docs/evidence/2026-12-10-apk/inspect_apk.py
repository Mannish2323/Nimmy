#!/usr/bin/env python3
"""Read-only APK metadata + Android signature verification using checked tools."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shlex
import subprocess
import sys
import zipfile

ROOT = Path(__file__).resolve().parent


def sha256(path):
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def run(command, log):
    result = subprocess.run(command, text=True, capture_output=True, timeout=120)
    log.write_text('Command: ' + shlex.join(command) + '\n\nSTDOUT:\n' +
                   result.stdout + '\nSTDERR:\n' + result.stderr +
                   '\nExit code: ' + str(result.returncode) + '\n')
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('apk', type=Path)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--expect-package', default='ai.nimmy.nimmy')
    parser.add_argument('--expect-version-name')
    parser.add_argument('--expect-version-code')
    parser.add_argument('--expect-min-sdk')
    args = parser.parse_args()
    apk = args.apk.resolve(strict=True)
    if not apk.is_file():
        raise ValueError('APK must be a regular file')
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    provenance = json.loads((ROOT / 'verified-tools.json').read_text())
    for name in ('aapt2', 'apksigner.jar'):
        if sha256(ROOT / 'tools' / name) != provenance['extracted'][name]['sha256']:
            raise ValueError('Inspection tool checksum changed: ' + name)
    with zipfile.ZipFile(apk) as archive:
        names = archive.namelist()
        if names.count('AndroidManifest.xml') != 1:
            raise ValueError('Expected exactly one AndroidManifest.xml')
        abis = sorted({name.split('/')[1] for name in names
                       if name.startswith('lib/') and
                       (name.endswith('/libflutter.so') or name.endswith('/libapp.so'))})
    badging = run([str(ROOT / 'tools' / 'aapt2'), 'dump', 'badging', str(apk)], out / 'aapt2-badging.txt')
    permissions = run([str(ROOT / 'tools' / 'aapt2'), 'dump', 'permissions', str(apk)], out / 'aapt2-permissions.txt')
    signature = run(['/usr/bin/java', '-jar', str(ROOT / 'tools' / 'apksigner.jar'),
                     'verify', '--verbose', '--print-certs', str(apk)], out / 'apksigner-verify.txt')
    package_line = next((line for line in badging.stdout.splitlines() if line.startswith('package: ')), '')
    attributes = dict(re.findall(r"([A-Za-z0-9_]+)='([^']*)'", package_line))

    def scalar(label):
        match = re.search(r'^' + re.escape(label) + r":'([^']*)'", badging.stdout, re.MULTILINE)
        return match.group(1) if match else None

    summary = {
        'apk': str(apk),
        'size_bytes': apk.stat().st_size,
        'sha256': sha256(apk),
        'package': attributes.get('name'),
        'version_name': attributes.get('versionName'),
        'version_code': attributes.get('versionCode'),
        'min_sdk': scalar('minSdkVersion') or scalar('sdkVersion'),
        'target_sdk': scalar('targetSdkVersion'),
        'debuggable': 'application-debuggable' in badging.stdout.splitlines(),
        'flutter_native_abis': abis,
        'manifest_read_exit_code': badging.returncode,
        'permissions_read_exit_code': permissions.returncode,
        'signature_verify_exit_code': signature.returncode,
        'signature_verifies': signature.returncode == 0,
        'certificate_sha256': re.findall(r'^(?:Signer #\d+|V\d(?:\.\d+)? Signer:) certificate SHA-256 digest: (.+)$', signature.stdout, re.MULTILINE),
        'signer_subjects': re.findall(r'^(?:Signer #\d+|V\d(?:\.\d+)? Signer:) certificate DN: (.+)$', signature.stdout, re.MULTILINE),
        'verified_schemes': dict(re.findall(r'^Verified using (.+?): (true|false)$', signature.stdout, re.MULTILINE)),
        'tools': {
            'android_build_tools': provenance['version'],
            'official_archive': provenance['url'],
            'publisher_checksum_type': provenance['checksum_type'],
            'publisher_checksum_verified': provenance['verified_publisher_checksum'],
            'archive_sha256': provenance['archive_sha256'],
        },
        'scope': 'Static metadata and signature integrity only; no install, launch, device, permission, audio, alarm or backend verification.',
    }
    failures = []
    for field, expected in (
        ('package', args.expect_package), ('version_name', args.expect_version_name),
        ('version_code', args.expect_version_code), ('min_sdk', args.expect_min_sdk),
    ):
        if expected is not None and summary[field] != expected:
            failures.append(f'{field}: expected {expected!r}, got {summary[field]!r}')
    if badging.returncode != 0:
        failures.append('AAPT2 manifest inspection failed; see raw log')
    if permissions.returncode != 0:
        failures.append('AAPT2 permission inspection failed; see raw log')
    if signature.returncode != 0:
        failures.append('Android signature verification failed; see raw log')
    if not summary['min_sdk'] or not summary['version_name'] or not summary['version_code']:
        failures.append('Required manifest metadata is missing')
    summary['inspection_failures'] = failures
    summary['inspection_passed'] = not failures
    rendered = json.dumps(summary, indent=2) + '\n'
    (out / 'apk-inspection.json').write_text(rendered)
    print(rendered, end='')
    return 1 if failures else 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError, subprocess.TimeoutExpired, zipfile.BadZipFile) as error:
        print('Inspection failed: ' + str(error), file=sys.stderr)
        sys.exit(2)
