import bpy
bpy.ops.wm.open_mainfile(filepath='/tmp/canoe/out.blend')
bpy.ops.export_scene.gltf(filepath='/tmp/canoe/outrigged_canoe.glb',export_format='GLB',export_yup=True,export_image_format='JPEG',export_jpeg_quality=85,export_apply=True,export_cameras=False,export_lights=False)
