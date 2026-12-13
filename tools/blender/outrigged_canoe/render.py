import bpy, sys, math
from mathutils import Vector
bpy.ops.wm.open_mainfile(filepath='/tmp/canoe/out.blend')
args=sys.argv[sys.argv.index('--')+1:]
which=args[0] if args else 'full'
for o in bpy.data.objects:
    if o.name in ('SailFurled',): o.hide_render = which!='furled'
    if o.name=='SailFull': o.hide_render = which=='furled'
sc=bpy.context.scene
sc.render.engine='CYCLES'; sc.cycles.samples=16; sc.cycles.device='CPU'
sc.render.resolution_x=960; sc.render.resolution_y=540
w=bpy.data.worlds.new('w'); sc.world=w; w.use_nodes=True; w.node_tree.nodes['Background'].inputs[0].default_value=(0.55,0.7,0.9,1); w.node_tree.nodes['Background'].inputs[1].default_value=0.8
bpy.ops.object.light_add(type='SUN',rotation=(math.radians(50),0,math.radians(-60))); bpy.context.object.data.energy=4
bpy.ops.mesh.primitive_plane_add(size=60,location=(0,0,0.0))
wm=bpy.data.materials.new('water'); wm.use_nodes=True; b=wm.node_tree.nodes['Principled BSDF']
b.inputs['Base Color'].default_value=(0.03,0.18,0.22,1); b.inputs['Roughness'].default_value=0.15
b.inputs['Alpha'].default_value=0.75
bpy.context.object.data.materials.append(wm)
cam=bpy.data.cameras.new('c'); co=bpy.data.objects.new('c',cam); sc.collection.objects.link(co); sc.camera=co
V=args[1] if len(args)>1 else 'ref'
pos={'ref':(13,-1.5,2.2),'bow':(6,-14,4),'stern':(5,13,4),'top':(0.01,0.01,22)}[V]
tgt={'ref':(0,0.5,2.4),'bow':(1,0,1.5),'stern':(1,0,1.5),'top':(1,0,0)}[V]
co.location=pos; d=Vector(tgt)-Vector(pos); co.rotation_euler=d.to_track_quat('-Z','Y').to_euler(); cam.lens=26
sc.render.filepath='/tmp/canoe/r_%s_%s.png'%(which,args[1] if len(args)>1 else 'ref')
bpy.ops.render.render(write_still=True)
pass
pass
