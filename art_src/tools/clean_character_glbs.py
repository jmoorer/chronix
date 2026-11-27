#!/usr/bin/env python3
"""Blender batch: strip junk meshes from cast GLBs, keep armature+char mesh, re-export.

Run:
  blender -b --python art_src/tools/clean_character_glbs.py
"""
from __future__ import annotations

from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2] / "assets" / "characters"


def _height(obj: bpy.types.Object) -> float:
	zs = [(obj.matrix_world @ Vector(c)).z for c in obj.bound_box]
	return max(zs) - min(zs)


def clean(path: Path) -> None:
	bpy.ops.wm.read_factory_settings(use_empty=True)
	bpy.ops.import_scene.gltf(filepath=str(path))

	removed = []
	for obj in list(bpy.data.objects):
		if obj.type != "MESH":
			continue
		name = obj.name.lower()
		verts = len(obj.data.vertices)
		junk = verts < 200 or "ico" in name or name.startswith("sphere")
		if junk:
			removed.append(f"{obj.name}({verts})")
			bpy.data.objects.remove(obj, do_unlink=True)

	meshes = [o for o in bpy.data.objects if o.type == "MESH"]
	arms = [o for o in bpy.data.objects if o.type == "ARMATURE"]
	if len(meshes) != 1 or len(arms) != 1:
		raise RuntimeError(f"{path.name}: expected 1 mesh + 1 armature, got {len(meshes)}/{len(arms)}")

	mesh = meshes[0]
	h = _height(mesh)
	if abs(h - 1.8) > 0.05:
		scale = 1.8 / h
		arms[0].scale *= scale
		bpy.context.view_layer.update()
		h = _height(mesh)

	# Pack images so Godot keeps embedded albedo.
	for img in bpy.data.images:
		if img.packed_file is None and img.size[0] > 0:
			img.pack()

	bpy.ops.export_scene.gltf(
		filepath=str(path),
		export_format="GLB",
		export_animations=False,
		export_skins=True,
		export_morph=False,
		export_apply=False,
	)
	print(f"OK {path.name}: mesh={mesh.name} verts={len(mesh.data.vertices)} h={h:.3f} removed={removed}")


def main() -> None:
	paths = sorted(p for p in ROOT.glob("*.glb") if p.is_file())
	if not paths:
		raise SystemExit(f"no glbs in {ROOT}")
	for path in paths:
		clean(path)
	print(f"cleaned {len(paths)} characters")


if __name__ == "__main__":
	main()
