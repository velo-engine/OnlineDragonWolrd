"""Make a MOSS GLB lighter for mobile: fewer triangles, a smaller JPEG texture. Skin weights and animation
clips are kept (Blender's Decimate keeps vertex groups).

    blender -b -P tools/moss/optimize_glb.py -- in.glb out.glb --tris 3000 --tex 512

Run by gen_assets.py after a model is downloaded; can be run by hand on any GLB.
"""
import sys

import bpy  # noqa: only inside Blender


def args():
    a = sys.argv[sys.argv.index("--") + 1:]
    src, dst = a[0], a[1]
    tris, tex = 3000, 512
    for i, k in enumerate(a):
        if k == "--tris":
            tris = int(a[i + 1])
        elif k == "--tex":
            tex = int(a[i + 1])
    return src, dst, tris, tex


def tri_count(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


def main():
    src, dst, target, tex = args()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=src)
    before = after = 0
    for ob in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
        n = tri_count(ob)
        before += n
        if n > target:
            bpy.context.view_layer.objects.active = ob
            mod = ob.modifiers.new("decimate", "DECIMATE")
            mod.decimate_type = "COLLAPSE"
            mod.ratio = target / n
            mod.use_collapse_triangulate = True
            # an armature modifier is first in the stack: decimate must be applied before it
            bpy.ops.object.modifier_move_to_index(modifier=mod.name, index=0)
            bpy.ops.object.modifier_apply(modifier=mod.name)
        after += tri_count(ob)
    for img in bpy.data.images:
        if img.size[0] > tex:
            img.scale(tex, tex)
    bpy.ops.export_scene.gltf(
        filepath=dst,
        export_format="GLB",
        export_image_format="JPEG",
        export_jpeg_quality=85,
        export_animations=True,
        export_skins=True,
        export_morph=False,
        export_apply=False,
        export_yup=True,
    )
    print(f"[optimize] {src}: {before} -> {after} tris, texture <= {tex}px")


main()
