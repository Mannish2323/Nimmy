#!/usr/bin/env python3
"""Verify the shipped Purple AI asset copies using only the Python standard library."""
import hashlib
import json
import math
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = Path(__file__).with_name('model-manifest.json')


def image_dimensions(data, mime):
    if mime == 'image/png':
        if data[:8] != b'\x89PNG\r\n\x1a\n' or data[12:16] != b'IHDR':
            raise ValueError('Invalid PNG texture')
        return list(struct.unpack_from('>II', data, 16))
    if mime != 'image/jpeg' or data[:2] != b'\xff\xd8':
        raise ValueError('Expected embedded PNG/JPEG texture')
    offset = 2
    while offset < len(data):
        if data[offset] != 0xff:
            raise ValueError('Invalid JPEG segment')
        while data[offset] == 0xff:
            offset += 1
        marker = data[offset]
        offset += 1
        if marker in (0xd8, 0xd9):
            continue
        length = struct.unpack_from('>H', data, offset)[0]
        if length < 2 or offset + length > len(data):
            raise ValueError('Invalid JPEG segment length')
        if marker in (0xc0, 0xc1, 0xc2):
            height, width = struct.unpack_from('>HH', data, offset + 3)
            return [width, height]
        offset += length
    raise ValueError('JPEG dimensions missing')


def inspect_glb(data):
    if not 20 <= len(data) <= 8 * 1024 * 1024:
        raise ValueError('Model exceeds the reviewed 8 MiB asset budget')
    if struct.unpack_from('<4sII', data) != (b'glTF', 2, len(data)):
        raise ValueError('Invalid GLB header')
    chunks = []
    offset = 12
    while offset < len(data):
        length, kind = struct.unpack_from('<II', data, offset)
        offset += 8
        if length % 4 or offset + length > len(data):
            raise ValueError('Invalid GLB chunk')
        chunks.append((kind, data[offset:offset + length]))
        offset += length
    if [item[0] for item in chunks] != [0x4e4f534a, 0x004e4942]:
        raise ValueError('Expected one JSON and one embedded binary chunk')
    gltf = json.loads(chunks[0][1])
    binary = chunks[1][1]
    if gltf.get('animations') or gltf.get('skins') or gltf.get('extensionsRequired'):
        raise ValueError('This reviewed static model needs no animation, rig or decoder')
    if len(gltf.get('buffers', [])) != 1 or gltf['buffers'][0].get('uri'):
        raise ValueError('Model must be self-contained')
    if gltf['buffers'][0]['byteLength'] > len(binary):
        raise ValueError('Invalid binary length')
    views = gltf['bufferViews']
    for view in views:
        start, length = view.get('byteOffset', 0), view['byteLength']
        if view['buffer'] != 0 or min(start, length) < 0 or start + length > len(binary) or view.get('extensions'):
            raise ValueError('Invalid or compressed buffer view')
    if len(gltf['meshes']) != 1 or len(gltf['meshes'][0]['primitives']) != 1:
        raise ValueError('Expected the one-mesh uploaded character')
    primitive = gltf['meshes'][0]['primitives'][0]
    if primitive.get('mode', 4) != 4 or primitive.get('targets'):
        raise ValueError('Expected static triangles')
    if len(gltf['materials']) != 1 or len(gltf['images']) != 3:
        raise ValueError('Original three-texture PBR material must be preserved')
    material = gltf['materials'][primitive['material']]
    if 'normalTexture' not in material or any(key not in material['pbrMetallicRoughness'] for key in ('baseColorTexture', 'metallicRoughnessTexture')):
        raise ValueError('PBR texture mapping missing')
    positions = gltf['accessors'][primitive['attributes']['POSITION']]
    indices = gltf['accessors'][primitive['indices']]
    if positions['componentType'] != 5126 or positions['type'] != 'VEC3':
        raise ValueError('Expected plain floating-point positions')
    if indices['componentType'] != 5125 or indices['type'] != 'SCALAR':
        raise ValueError('Expected unsigned 32-bit triangle indices')
    vertices, triangles = positions['count'], indices['count'] // 3
    if vertices > 130_000 or triangles > 110_000 or indices['count'] % 3:
        raise ValueError('Model geometry exceeds reviewed budget')
    position_view = views[positions['bufferView']]
    index_view = views[indices['bufferView']]
    if position_view.get('byteStride', 12) != 12 or index_view.get('byteStride', 4) != 4:
        raise ValueError('Unexpected interleaved data')
    start = position_view.get('byteOffset', 0) + positions.get('byteOffset', 0)
    coordinates = list(struct.iter_unpack('<fff', binary[start:start + vertices * 12]))
    if len(coordinates) != vertices or any(not math.isfinite(value) for xyz in coordinates for value in xyz):
        raise ValueError('Invalid position data')
    lower = [min(xyz[axis] for xyz in coordinates) for axis in range(3)]
    upper = [max(xyz[axis] for xyz in coordinates) for axis in range(3)]
    if any(abs(actual - declared) > 1e-5 for actual, declared in zip(lower + upper, positions['min'] + positions['max'])):
        raise ValueError('Position bounds do not match geometry')
    if abs(lower[1]) > 1e-5 or any(abs(lower[axis] + upper[axis]) > 1e-5 for axis in (0, 2)):
        raise ValueError('Model must be centered with its feet at Y=0')
    start = index_view.get('byteOffset', 0) + indices.get('byteOffset', 0)
    index_data = binary[start:start + indices['count'] * 4]
    if len(index_data) != indices['count'] * 4 or max(item[0] for item in struct.iter_unpack('<I', index_data)) >= vertices:
        raise ValueError('Triangle references an invalid vertex')
    textures = []
    for image in gltf['images']:
        if image.get('uri'):
            raise ValueError('External texture URI is not allowed')
        view = views[image['bufferView']]
        start = view.get('byteOffset', 0)
        dimensions = image_dimensions(binary[start:start + view['byteLength']], image['mimeType'])
        if max(dimensions) > 2048:
            raise ValueError('Texture exceeds reviewed dimension budget')
        textures.append({'name': image['name'], 'mimeType': image['mimeType'], 'dimensions': dimensions, 'bytes': view['byteLength']})
    return {'vertices': vertices, 'triangles': triangles, 'bounds': {'min': lower, 'max': upper},
            'textures': textures, 'rigged': False, 'animationClips': 0, 'requiredExtensions': []}


def main():
    manifest = json.loads(MANIFEST.read_text())
    checked = []
    for asset in manifest['assets']:
        reference = None
        for relative in asset['copies']:
            path = ROOT / relative
            data = path.read_bytes()
            digest = hashlib.sha256(data).hexdigest()
            if digest != asset['sha256'] or len(data) != asset['bytes']:
                raise ValueError(f'Asset differs from the reviewed manifest: {relative}')
            if reference is not None and data != reference:
                raise ValueError(f'Cross-platform copies differ: {relative}')
            reference = data
            checked.append(relative)
        if asset['name'].endswith('.glb'):
            actual = inspect_glb(reference)
            if actual != manifest['runtime']:
                raise ValueError('Model geometry/material metadata changed')
    print(json.dumps({'result': 'PASS', 'filesChecked': len(checked), 'modelBytes': manifest['assets'][0]['bytes'],
                      'runtime': manifest['runtime'], 'sourceSha256': manifest['source']['sha256']}, indent=2))


if __name__ == '__main__':
    main()
