"""Inspect a GLB with Blender (bpy) and render it from several angles. Spends no Meshy credits. Never touches Godot.
   python3 -m venv /tmp/bpyenv && /tmp/bpyenv/bin/pip install bpy==5.3.0     (Python 3.13; about 430 MB, cloud container only)
   /tmp/bpyenv/bin/python tools/assets/glb_inspect.py MODEL.glb OUT_DIR [--views 6] [--size 768]
Prints JSON: triangles, vertices, meshes, materials, textures (size), bones, clips, bounds (m), lowest point; pictures in OUT_DIR."""
import bpy, sys, json, math, os
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
if len(args) < 2 or not os.path.isfile(args[0]):
    sys.exit("usage: glb_inspect.py MODEL.glb OUT_DIR [--views 6] [--size 768]  (rest pose only; render clips separately)")
src, out = args[0], args[1]
views = int(args[args.index("--views") + 1]) if "--views" in args else 6
size = int(args[args.index("--size") + 1]) if "--size" in args else 768
os.makedirs(out, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
dg = bpy.context.evaluated_depsgraph_get()
tris = verts = 0; lo = Vector((1e9,)*3); hi = Vector((-1e9,)*3); meshes = []
for o in bpy.context.scene.objects:
    if o.type != "MESH": continue
    e = o.evaluated_get(dg); m = e.to_mesh(); m.calc_loop_triangles()
    tris += len(m.loop_triangles); verts += len(m.vertices); meshes.append(o.name)
    for v in m.vertices:
        w = o.matrix_world @ v.co; lo = Vector(map(min, lo, w)); hi = Vector(map(max, hi, w))
    e.to_mesh_clear()
dims = hi - lo
info = {
    "file": os.path.basename(src), "triangles": tris, "vertices": verts, "meshes": len(meshes),
    "materials": sorted({s.material.name for o in bpy.context.scene.objects if o.type == "MESH" for s in o.material_slots if s.material}),
    "textures": sorted({f"{i.name} {i.size[0]}x{i.size[1]}" for i in bpy.data.images if i.size[0]}),
    "bones": sum(len(a.data.bones) for a in bpy.context.scene.objects if a.type == "ARMATURE"),
    "clips": [a.name for a in bpy.data.actions],
    "size_m_xyz_blender": [round(x, 3) for x in dims],  # Blender Z up; glTF/Godot Y up
    "lowest_point_m": round(lo.z, 3),
}

# camera ring + one from above; plain world light so colours read true
scene = bpy.context.scene
scene.render.engine = "CYCLES"; scene.cycles.samples = 16; scene.cycles.device = "CPU"  # EEVEE needs a GPU; the cloud has none
scene.render.resolution_x = scene.render.resolution_y = size
scene.world = bpy.data.worlds.new("w"); scene.world.use_nodes = True
scene.world.node_tree.nodes["Background"].inputs[1].default_value = 1.0
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN")); scene.collection.objects.link(sun); sun.rotation_euler = (0.8, 0.2, 0.6)
c = (lo + hi) / 2; r = max(dims.length / 2, 0.01)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); scene.collection.objects.link(cam); scene.camera = cam
cam.data.lens = 50; dist = r / math.tan(cam.data.angle / 2) * 1.15
shots = [(360 / views * k, 15) for k in range(views)] + [(0, 80)]
for k, (yaw, pitch) in enumerate(shots):
    y, p = math.radians(yaw), math.radians(pitch)
    cam.location = c + Vector((math.sin(y) * math.cos(p), -math.cos(y) * math.cos(p), math.sin(p))) * dist
    cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.render.filepath = os.path.join(out, f"view_{k:02d}_yaw{int(yaw)}_pitch{pitch}.png")
    bpy.ops.render.render(write_still=True)
info["renders"] = len(shots)
print("GLB_INSPECT " + json.dumps(info))
