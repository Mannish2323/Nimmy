#!/usr/bin/env python3
"""Prepare a deterministic, allowlisted FastAPI source directory; never deploy.

For a flat CLI/file upload the project root setting must be empty. For a
repository-shaped upload it must be services/nimmy-cloud-gateway. Reject the
mismatch before creating any output or calling a remote service.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import tempfile

SERVICE = Path('services/nimmy-cloud-gateway')
FILES = ('app.py', 'requirements.txt', '.python-version')


def stage(repo: Path, output: Path, layout: str, project_root: str) -> dict:
    if layout not in ('service-root', 'repository-root'):
        raise ValueError('Unsupported source layout.')
    # Vercel represents the default root as empty, null or a dot. The CLI
    # takes an empty string for the first two representations.
    configured = project_root.strip()
    if configured == '.':
        configured = ''
    expected = '' if layout == 'service-root' else SERVICE.as_posix()
    if configured != expected:
        raise ValueError('Source layout does not match the Vercel Root Directory. '
                         f'Use {expected or "an empty Root Directory"} for {layout}.')
    repo = repo.resolve(strict=True)
    service = repo / SERVICE
    if not service.is_dir() or service.resolve() != service:
        raise ValueError('Reviewed service directory is absent or symlinked.')
    output = output.absolute()
    # Never overwrite another deployment bundle or write into source.
    if output.exists() or output.is_symlink():
        raise ValueError('Output path already exists; choose a new directory.')
    output = output.parent.resolve(strict=True) / output.name
    if output == repo or repo in output.parents:
        raise ValueError('Choose an output directory outside the source repository.')
    content = {}
    for filename in FILES:
        path = service / filename
        if path.is_symlink() or not path.is_file():
            raise ValueError(f'Required regular source file missing: {filename}')
        content[filename] = path.read_bytes()
        if not content[filename].strip():
            raise ValueError(f'Required source file is empty: {filename}')
    if content['.python-version'].strip() != b'3.12':
        raise ValueError('Expected the reviewed Python 3.12 runtime pin.')
    # Syntax check without importing/executing the service or making network calls.
    compile(content['app.py'], 'app.py', 'exec')
    tmp = Path(tempfile.mkdtemp(prefix='.nimmy-stage-', dir=output.parent))
    try:
        destination = tmp if layout == 'service-root' else tmp / SERVICE
        destination.mkdir(parents=True, exist_ok=True)
        for filename, data in content.items():
            (destination / filename).write_bytes(data)
        root = tmp / configured if configured else tmp
        if not all((root / name).is_file() for name in FILES):
            raise ValueError('Staged root directory failed the entrypoint check.')
        # A private temporary directory becomes the new output. No credentials,
        # .env, .git, test files or other monorepo files are copied.
        if output.exists() or output.is_symlink():
            raise ValueError('Output path appeared during staging; refusing overwrite.')
        tmp.rename(output)
    finally:
        if tmp.exists():
            shutil.rmtree(tmp)
    return {
        'layout': layout,
        'project_root_directory': configured or None,
        'source_directory': str(output),
        'files': {str(Path(expected) / name): hashlib.sha256(data).hexdigest()
                  for name, data in content.items()},
        'deployed': False,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--repo', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    parser.add_argument('--layout', required=True, choices=('service-root', 'repository-root'))
    parser.add_argument('--project-root', required=True,
                        help='Exact current Vercel Root Directory; use an empty string for default.')
    args = parser.parse_args()
    try:
        manifest = stage(args.repo, args.output, args.layout, args.project_root)
    except (ValueError, OSError, SyntaxError) as error:
        parser.exit(2, f'Staging failed: {error}\n')
    print(json.dumps(manifest, indent=2))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
