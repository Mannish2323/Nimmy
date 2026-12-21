"""Prepare a reduced static companion and inspect its original viewing angles.

Run with Blender 4.3.2 after decode_meshopt.mjs:
  blender -b --factory-startup -t 4 --python prepare_model.py -- INPUT OUTPUT_DIR
Original upload is never overwritten. This is mesh/texture preparation, not rigging.
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

args = sys.argv[sys.argv.index('--') + 1:]
source, directory = Path(args[0]), Path(args[1])
target_triangles = int(args[2]) if len(args) > 2 else 100_000
directory.mkdir(parents=True, exist_ok=True)
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
bpy.ops.import_scene.gltf(filepath=str(source))
meshes = [o for o in bpy.context.scene.objects if o.type == 'MESH']
if len(meshes) != 1:
    raise RuntimeError('The supplied companion contract expects one mesh')
model = meshes[0]
model.name = 'NimmyPurpleAI'
bpy.context.view_layer.objects.active = model
model.select_set(True)
bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
bounds = [model.matrix_world @ Vector(v) for v in model.bound_box]
lower = Vector(tuple(min(v[i] for v in bounds) for i in range(3)))
upper = Vector(tuple(max(v[i] for v in bounds) for i in range(3)))
model.location -= Vector(((lower.x + upper.x) / 2, (lower.y + upper.y) / 2, lower.z))
bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)
source_triangles = sum(len(p.vertices) - 2 for p in model.data.polygons)
report = {'blender': bpy.app.version_string, 'sourceVertices': len(model.data.vertices),
          'sourceTriangles': source_triangles, 'targetTriangles': target_triangles,
          'rigged': False, 'animationClips': 0, 'texturePreparation': []}
for material in model.data.materials:
    if not material or not material.use_nodes:
        continue
    for node in material.node_tree.nodes:
        if node.type != 'TEX_IMAGE' or not node.image:
            continue
        image = node.image
        maximum = 2048 if image.name.startswith('Color') else 1024
        old = list(image.size)
        if max(old) > maximum:
            scale = maximum / max(old)
            image.scale(round(old[0] * scale), round(old[1] * scale))
        image.pack()
        report['texturePreparation'].append({'name': image.name, 'before': old, 'after': list(image.size)})

scene = bpy.context.scene
scene.render.engine = 'CYCLES'
scene.cycles.device = 'CPU'
scene.cycles.samples = 24
# This installed Blender build has no OpenImageDenoise support.
scene.cycles.use_denoising = False
scene.render.use_persistent_data = True
scene.render.resolution_x = 480
scene.render.resolution_y = 640
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = 'PNG'
scene.render.image_settings.color_mode = 'RGBA'
scene.render.film_transparent = True
scene.world.use_nodes = True
scene.world.node_tree.nodes['Background'].inputs['Color'].default_value = (0.32, 0.34, 0.4, 1)
scene.world.node_tree.nodes['Background'].inputs['Strength'].default_value = 0.65
scene.view_settings.view_transform = 'AgX'
height = upper.z - lower.z
center = Vector((0, 0, height * 0.51))
camera_data = bpy.data.cameras.new('CompanionCamera')
camera = bpy.data.objects.new('CompanionCamera', camera_data)
scene.collection.objects.link(camera)
scene.camera = camera
camera_data.type = 'ORTHO'
camera_data.ortho_scale = height * 1.13
lights = []
for name, position, energy, size in [
    ('Key', (-1.3, -1.8, 2.0), 180, 2.0),
    ('Fill', (1.6, -0.8, 1.3), 100, 1.8),
    ('Rim', (0.7, 1.3, 1.7), 140, 1.4),
]:
    data = bpy.data.lights.new(name, 'AREA')
    data.energy = energy
    data.shape = 'DISK'
    data.size = size
    obj = bpy.data.objects.new(name, data)
    scene.collection.objects.link(obj)
    lights.append((obj, position))

def angle_view(degrees, prefix):
    angle = math.radians(degrees)
    def rotated(position):
        x, y, z = position
        return Vector((x * math.cos(angle) - y * math.sin(angle), x * math.sin(angle) + y * math.cos(angle), z))
    camera.location = rotated((0, -2.2, height * 0.54))
    camera.rotation_euler = (center - camera.location).to_track_quat('-Z', 'Y').to_euler()
    for light, position in lights:
        light.location = rotated(position)
        light.rotation_euler = (center - light.location).to_track_quat('-Z', 'Y').to_euler()
    scene.render.filepath = str(directory / f'{prefix}-{degrees}.png')
    bpy.ops.render.render(write_still=True)
    print('RENDERED', scene.render.filepath, flush=True)

print('SOURCE', json.dumps(report), flush=True)
for degrees in (0, 90, 180, 270):
    angle_view(degrees, 'source')

bpy.ops.object.select_all(action='DESELECT')
model.select_set(True)
bpy.context.view_layer.objects.active = model
modifier = model.modifiers.new('RuntimeTriangleBudget', 'DECIMATE')
modifier.decimate_type = 'COLLAPSE'
modifier.ratio = min(1.0, target_triangles / source_triangles)
modifier.use_collapse_triangulate = True
bpy.ops.object.modifier_apply(modifier=modifier.name)
report['runtimeVertices'] = len(model.data.vertices)
report['runtimeTriangles'] = sum(len(p.vertices) - 2 for p in model.data.polygons)
report['sourceHeight'] = height
report['selectedOrientationDegrees'] = None
(directory / 'preparation.json').write_text(json.dumps(report, indent=2) + '\n')
bpy.ops.wm.save_as_mainfile(filepath=str(directory / 'optimized-unoriented.blend'))
print('OPTIMIZED', json.dumps(report), flush=True)
for degrees in (0, 90, 180, 270):
    angle_view(degrees, 'optimized')
