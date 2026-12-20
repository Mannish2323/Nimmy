"""Orient/export the optimized uploaded model and render its real portraits.

Blender 4.3.2:
  blender -b --factory-startup -t 4 --python finalize_model.py -- BLEND OUTPUT_DIR
The imported model's visually inspected front is +X in Blender coordinates.
Rotating -90 degrees around Z makes the exported glTF front +Z (Y up).
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

source, directory = map(Path, sys.argv[sys.argv.index('--') + 1:])
directory.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=str(source))
model = bpy.data.objects['NimmyPurpleAI']
bpy.ops.object.select_all(action='DESELECT')
model.select_set(True)
bpy.context.view_layer.objects.active = model
model.rotation_mode = 'XYZ'
model.rotation_euler.z = -math.pi / 2
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

bounds = [model.matrix_world @ Vector(v) for v in model.bound_box]
lower = Vector(tuple(min(v[i] for v in bounds) for i in range(3)))
upper = Vector(tuple(max(v[i] for v in bounds) for i in range(3)))
height = upper.z - lower.z
# Simplification may move the extreme vertices slightly. Ground/center again.
model.location -= Vector(((lower.x + upper.x) / 2, (lower.y + upper.y) / 2, lower.z))
bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)
model['identity'] = 'Nimmy Purple AI'
model['source'] = 'User-supplied Tripo PBR GLB'
model['rigged'] = False
model['animation_clips'] = 0

# Preserve the actual PBR textures; use efficient JPEG for the opaque color/ORM
# and lossless PNG for normal-map data. No model colors or facial details change.
texture_directory = directory / 'textures'
texture_directory.mkdir(exist_ok=True)
for material in model.data.materials:
    if material and material.use_nodes:
        for node in material.node_tree.nodes:
            if node.type == 'TEX_IMAGE' and node.image:
                image = node.image
                is_normal = image.name.startswith('Normal')
                image.file_format = 'PNG' if is_normal else 'JPEG'
                image.filepath_raw = str(texture_directory / (image.name + ('.png' if is_normal else '.jpg')))
                image.save()
                if image.packed_file:
                    image.unpack(method='REMOVE')
                image.reload()
                image.pack()

destination = directory / 'nimmy-purple-ai.glb'
bpy.ops.export_scene.gltf(
    filepath=str(destination), export_format='GLB', use_selection=True,
    export_animations=False, export_skins=False, export_morph=False,
    export_extras=True, export_yup=True, export_apply=True,
    export_image_format='AUTO', export_image_quality=90,
    export_cameras=False, export_lights=False,
)

scene = bpy.context.scene
scene.cycles.samples = 64
scene.cycles.use_denoising = False
camera = scene.camera
for name, position in [
    ('Key', (-1.3, -1.8, 2.0)),
    ('Fill', (1.6, -0.8, 1.3)),
    ('Rim', (0.7, 1.3, 1.7)),
]:
    light = bpy.data.objects[name]
    light.location = Vector(position)
    light.rotation_euler = (Vector((0, 0, height * 0.51)) - light.location).to_track_quat('-Z', 'Y').to_euler()

def render(name, width, height_pixels, center_fraction, scale):
    target = Vector((0, 0, height * center_fraction))
    camera.location = Vector((0, -2.2, target.z + height * 0.03))
    camera.rotation_euler = (target - camera.location).to_track_quat('-Z', 'Y').to_euler()
    camera.data.ortho_scale = height * scale
    scene.render.resolution_x = width
    scene.render.resolution_y = height_pixels
    scene.render.filepath = str(directory / name)
    bpy.ops.render.render(write_still=True)

render('nimmy-purple-ai-poster.png', 768, 1024, 0.51, 1.13)
render('nimmy-purple-ai-avatar.png', 512, 512, 0.845, 0.35)
(directory / 'orientation.json').write_text(json.dumps({
    'front': '+Z', 'up': '+Y', 'feetY': 0,
    'blenderRotationDegrees': -90,
    'height': height,
    'poster': {'width': 768, 'height': 1024, 'targetHeightFraction': 0.51, 'orthoScaleHeightFraction': 1.13},
    'avatar': {'width': 512, 'height': 512, 'targetHeightFraction': 0.845, 'orthoScaleHeightFraction': 0.35},
    'rigged': False, 'animationClips': 0,
}, indent=2) + '\n')
print('FINALIZED', str(destination), destination.stat().st_size, flush=True)
