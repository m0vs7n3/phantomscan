"""Convert a USDZ model to GLB with Blender (headless).
Usage: blender -b -P tools/usdz_to_glb.py -- <in.usdz> <out.glb> [longest_dimension_metres]
If longest_dimension_metres is given, the scene is uniformly rescaled so its largest
bounding-box extent equals that value. Use this to restore metric scale for non-LiDAR
JPEG captures, which carry no depth.
"""
import bpy, sys, math
from mathutils import Matrix

argv = sys.argv[sys.argv.index("--") + 1:]
inp, outp = argv[0], argv[1]
target = float(argv[2]) if len(argv) > 2 else None

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.usd_import(filepath=inp)

def scene_bbox():
    lo = [1e9, 1e9, 1e9]; hi = [-1e9, -1e9, -1e9]
    for ob in bpy.context.scene.objects:
        if ob.type != 'MESH':
            continue
        for corner in ob.bound_box:
            w = ob.matrix_world @ __import__('mathutils').Vector(corner)
            for i in range(3):
                lo[i] = min(lo[i], w[i]); hi[i] = max(hi[i], w[i])
    return [hi[i] - lo[i] for i in range(3)]

dims = scene_bbox()
print("IMPORTED_DIMS", [round(d, 5) for d in dims])
if target is not None and max(dims) > 0:
    factor = target / max(dims)
    for ob in bpy.context.scene.objects:
        if ob.parent is None:
            ob.matrix_world = Matrix.Scale(factor, 4) @ ob.matrix_world
    bpy.context.view_layer.update()
    print("SCALED_TO_LONGEST", target, "factor", round(factor, 5), "new_dims", [round(d, 5) for d in scene_bbox()])

bpy.ops.export_scene.gltf(filepath=outp, export_format='GLB', export_apply=True)
print("EXPORTED", outp)
