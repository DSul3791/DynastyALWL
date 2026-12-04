# Starter tool models (Meshy)

Made 4 Dec 2026 with the Meshy connector (thread "Make the starter tool models"), approved by Dave the same night: "they all look great. put them in". New looks for existing tools; nothing Dave made is replaced. Process: `docs/assets/MESHY_PIPELINE.md`; credits: `docs/assets/MESHY_LEDGER.md` (147 credits).

| GLB | Item | Triangles | Length in game (looks.json) |
|---|---|---:|---:|
| stone_axe.glb | stone_axe | 4,900 | 0.60 m |
| stone_pickaxe.glb | stone_pickaxe (ART_OVERRIDES in basic_look.gd) | 4,899 | 0.60 m |
| stone_knife.glb | stone_knife | 3,177 | 0.19 m |
| stone_hammer.glb | stone_hammer | 4,518 | 0.40 m |
| wooden_shovel.glb | wooden_shovel | 4,899 | 1.20 m |
| wooden_hoe.glb | wooden_hoe | 4,032 | 1.30 m |
| torch.glb | torch | 3,239 | 0.60 m |

Each file: one mesh, one material, embedded base colour, roughness and normal textures; metallic 0. File axes: handle along +Y (handle end at y = 0, head up), centred in x and z; real size in metres. `model_turn` puts +Y on the game's +x (grip at -x) and the head's spread across z, as the procedural shapes lie (the axe's edge and the hoe's blade toward +z). Geometry meshy-t2.5 (smart topology), texture meshy-7 PBR with a written prompt; pickaxe, hoe and torch from a reference picture (image_to_3d). Checked from 5 sides in Blender in the cloud; not checked in Godot until the Lane A import.

Lane A's first look in Godot (4 Dec 2026): the pickaxe was drawn at 0.8 m with a 0.58 m head and the knife at 0.25 m with a yellow-orange blade. The pickaxe is now 0.6 m (head about 0.44 m, a real one-hand stone pick) and the knife 0.19 m (a real hafted flint knife). The knife's blade colour is in its texture, so the saturated orange of its base colour was turned to flint grey in Blender (`/mnt/project-files/assets/starter_tools/flint.py`, cracks and shading kept; no new Meshy run). Textures are 1024 px JPEG once Lane A swaps in the small copies (`/mnt/project-files/assets/starter_tools/final_1k/`, 2.8 MB for all seven); the 2048 px originals stay in the project files.
