#!/usr/bin/env python3
"""Install reviewed Blender outputs; Pillow is used only for PNG-to-WebP encoding.

Usage: python install_assets.py ORIGINAL_UPLOAD.glb PREPARATION_DIRECTORY
Run after visually checking the original, simplified model, and final portraits.
"""
import hashlib
import json
import shutil
import sys
from pathlib import Path

from PIL import Image

from verify_assets import ROOT, MANIFEST, inspect_glb

original, prepared = map(Path, sys.argv[1:])
final = prepared / 'final'
for kind in ('poster', 'avatar'):
    with Image.open(final / f'nimmy-purple-ai-{kind}.png') as image:
        image.save(final / f'nimmy-purple-ai-{kind}.webp', format='WEBP', quality=90, method=6)

web = 'apps/web/public/models'
android = 'apps/mobile/android/app/src/main/assets/companion'
flutter = 'apps/mobile/assets/companion'
destinations = {
    'nimmy-purple-ai.glb': [web, android],
    'nimmy-purple-ai-poster.webp': [web, android, flutter],
    'nimmy-purple-ai-avatar.webp': [web, android, flutter],
}
assets = []
for name, directories in destinations.items():
    source = final / name
    data = source.read_bytes()
    copies = []
    for directory in directories:
        destination = ROOT / directory / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, destination)
        copies.append(destination.relative_to(ROOT).as_posix())
    assets.append({'name': name, 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest(), 'copies': copies})

preparation = json.loads((prepared / 'preparation.json').read_text())
orientation = json.loads((final / 'orientation.json').read_text())
manifest = {
    'schemaVersion': 1,
    'identity': 'Nimmy Purple AI',
    'source': {'filename': original.name, 'bytes': original.stat().st_size,
               'sha256': hashlib.sha256(original.read_bytes()).hexdigest(),
               'vertices': preparation['sourceVertices'], 'triangles': preparation['sourceTriangles'],
               'requiredExtensions': ['KHR_mesh_quantization', 'EXT_meshopt_compression'],
               'rigged': False, 'animationClips': 0},
    'preparation': {'blender': preparation['blender'], 'decoder': 'three@0.186.0 MeshoptDecoder',
                    'decimateTargetTriangles': preparation['targetTriangles'],
                    'geometryVerticesBeforeGltfSeamSplitting': preparation['runtimeVertices'],
                    'texturePreparation': preparation['texturePreparation'],
                    'portraitWebpQuality': 90, 'portraitWebpMethod': 6,
                    'orientation': orientation},
    'runtime': inspect_glb((final / 'nimmy-purple-ai.glb').read_bytes()),
    'assets': assets,
}
MANIFEST.write_text(json.dumps(manifest, indent=2) + '\n')
print(json.dumps({'manifest': str(MANIFEST.relative_to(ROOT)), 'assets': assets}, indent=2))
