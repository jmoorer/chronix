# AAA Character Polish (Reuse-First) Implementation Plan

> **For agentic workers:** Execute task-by-task. No Meshy regenerates unless a char fails visual QA after polish.

**Goal:** Full cast looks AAA in-game without re-spending generation credits. Keep shared 24-bone skeleton + `animations.glb`.

**Approach:** Reuse existing Meshy concepts/meshes/rigs/anims. Blender cleanup + Godot material/shader upgrade. Spend 0 credits unless forced.

## Files

| Path | Role |
|------|------|
| `assets/characters/*.glb` | Rigged cast (rewrite cleaned exports) |
| `assets/characters/character.gdshader` | Shared PBR-ish look, trim/rim/flash |
| `scripts/character_rig.gd` | Material setup / mesh pick |
| `art_src/manifest.json` | Provenance; note polish pass |
| `shots/rig_lineup.tscn` | Visual QA |

## Tasks

### Task 1: Blender cleanup (0 credits)

- [x] Batch-import each `assets/characters/*.glb`
- [x] Delete non-character junk (e.g. Icosphere helpers)
- [x] Keep single skinned mesh + armature; height 1.800 m
- [x] Export GLB back over same path
- [x] Verify bone names unchanged (shared anim library)

### Task 2: Godot AAA shader pass

- [x] Upgrade `character.gdshader`: roughness/metallic from albedo, soft SSS skin, sharper trim emissive, subtle detail from luminance
- [x] Tune `character_rig.gd` material params + largest-mesh picker
- [x] Keep trim_mask / rim / flash instance API

### Task 3: Verify in engine

- [x] `probe_rig.gd` + cast load check (all 10) — lineup PNG needs windowed Godot (`frame_post_draw` hangs headless)
- [x] Confirm all 10 characters load + animate
- [x] Report credit spend (target: 0) → **0 credits**

## Out of scope

- Full Meshy regen / new concepts
- New enemy kinds (roadmap #4)
- Mixing fighting-game Meshy batch into Chronix
