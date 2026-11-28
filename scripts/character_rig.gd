class_name CharacterRig
extends Node3D
## Rigged Meshy character (player, enemies, bosses, menu). Owners set the state flags each frame
## and call play() for one-shots. Model faces -Z. All ten models share one 24-bone skeleton, so a
## single AnimationLibrary (assets/animations/animations.glb) drives every AnimationTree.

signal ragdoll_settled(hips: Vector3)

const MODEL_PATH := "res://assets/characters/%s.glb"
const ANIMS_PATH := "res://assets/animations/animations.glb"
const SHADER := preload("res://assets/characters/character.gdshader")
const LIB := &"c"
const PIVOT := 0.95
const WALK_SPEED := 1.6
const RUN_SPEED := 4.6
const MAX_RAGDOLLS := 6
const TRIMS: Array[StringName] = [
	&"player", &"esper", &"pyro", &"cryo", &"electro", &"boss_master", &"boss_echo",
]
const LOOPS: Array[StringName] = [&"idle", &"idle_combat", &"walk", &"run", &"skydive", &"struggle"]
const UPPER_BONES: Array[StringName] = [
	&"Spine02", &"Spine01", &"Spine", &"neck", &"Head", &"head_end", &"headfront",
	&"LeftShoulder", &"LeftArm", &"LeftForeArm", &"LeftHand",
	&"RightShoulder", &"RightArm", &"RightForeArm", &"RightHand",
]
## One-shots: [clip, slice start, key moment, slice end, where the key lands (0-1) in the owner's
## requested length, full body]. Seeking by hand keeps the old contract: resetting _action_t holds
## the first frame (the slam wind-up does this during its hop).
const ACTIONS: Dictionary[StringName, Array] = {
	&"push": [&"cast", 1.45, 1.9, 2.6, 0.25, false],
	&"cast": [&"cast", 1.0, 1.9, 2.6, 0.6, false],
	&"grab": [&"cast", 1.6, 1.95, 2.4, 0.45, false],
	&"throw": [&"throw", 1.45, 1.95, 2.3, 0.3, false],
	&"lift": [&"lift", 0.6, 1.9, 2.15, 0.6, true],
	&"slam": [&"slam", 1.1, 1.65, 2.4, 0.1, true],
	&"punch": [&"punch", 1.3, 1.9, 2.5, 0.5, false],
	&"shoot": [&"shoot", 1.0, 1.1, 1.35, 0.3, false],
	&"hurt": [&"hurt", 0.0, 0.3, 0.7, 0.4, false],
}
## Held poses sampled from a clip: [clip, time].
const POSES: Dictionary[StringName, Array] = {
	&"aim_gun": [&"shoot", 1.2],
	&"aim": [&"cast", 2.3],
	&"hold": [&"throw", 1.5],
	&"shield": [&"block", 1.0],
	&"channel": [&"cast", 0.45],
	&"air": [&"jump", 0.8],
}
const BASE_STATES: Array[StringName] = [&"ground", &"air", &"fly", &"struggle", &"tumble", &"dead"]
## [bone, tip bone, radius, mass, swing, twist]. Unlisted bones ride on their nearest listed parent.
const RAGDOLL: Array[Array] = [
	[&"Hips", &"Spine01", 0.14, 10.0, 0.0, 0.0],
	[&"Spine01", &"neck", 0.15, 10.0, 30.0, 20.0],
	[&"Head", &"head_end", 0.11, 4.0, 40.0, 40.0],
	[&"LeftArm", &"LeftForeArm", 0.055, 2.0, 80.0, 30.0],
	[&"LeftForeArm", &"LeftHand", 0.045, 1.5, 75.0, 10.0],
	[&"RightArm", &"RightForeArm", 0.055, 2.0, 80.0, 30.0],
	[&"RightForeArm", &"RightHand", 0.045, 1.5, 75.0, 10.0],
	[&"LeftUpLeg", &"LeftLeg", 0.08, 6.0, 60.0, 15.0],
	[&"LeftLeg", &"LeftFoot", 0.06, 4.0, 75.0, 5.0],
	[&"RightUpLeg", &"RightLeg", 0.08, 6.0, 60.0, 15.0],
	[&"RightLeg", &"RightFoot", 0.06, 4.0, 75.0, 5.0],
]

static var _library: AnimationLibrary
static var _materials: Dictionary[StringName, ShaderMaterial] = {}
static var _active_ragdolls := 0

var character: StringName = &"player"
var combat_idle := false
var glow_color := Color(0, 0, 0, 0):
	set(v):
		glow_color = v
		_apply_glow()
var has_gun := false

# State flags written by the owner.
var move_speed := 0.0
var airborne := false
var flying := false
var fly_ratio := 0.0
var aiming := false
var holding := false
var shielding := false
var channel := 0.0
var tumbling := false
var dead := false
var struggle := false
var hover := false
var dodging := false
var frozen := false:
	set(v):
		frozen = v
		if _tree and not ragdolling:
			_tree.active = not v

var hand_l: Node3D
var hand_r: Node3D
var visual_root: Node3D
var ragdolling := false

var _model: Node3D
var _skel: Skeleton3D
var _mesh: MeshInstance3D
var _tree: AnimationTree
var _time := 0.0
var _action: StringName = &""
var _action_t := 0.0
var _action_len := 1.0
var _act_blend: AnimationNodeBlend2
var _act_w := 0.0
var _overlay_w := 0.0
var _overlay: StringName = &""
var _base: StringName = &""
var _base_energy := 0.0
var _base_color := Color.BLACK
var _flash_energy := 0.0
var _flash_color := Color.WHITE
var _tumble_spin := Vector3.ZERO
var _tumble_rot := Vector3.ZERO
var _sim: PhysicalBoneSimulator3D
var _bones: Array[PhysicalBone3D] = []
var _rag_time := 0.0
var _rag_still := 0.0


func _ready() -> void:
	visual_root = Node3D.new()
	visual_root.position.y = PIVOT
	add_child(visual_root)
	_model = (load(MODEL_PATH % character) as PackedScene).instantiate() as Node3D
	_model.rotation.y = PI
	_model.position.y = -PIVOT
	visual_root.add_child(_model)
	_skel = _model.find_children("*", "Skeleton3D")[0] as Skeleton3D
	_mesh = _pick_mesh(_skel)
	_mesh.material_override = _material(character, _mesh)
	hand_l = _attach(&"LeftHand")
	hand_r = _attach(&"RightHand")
	if has_gun:
		_build_gun()

	_tree = AnimationTree.new()
	_tree.add_animation_library(LIB, _get_library())
	_tree.tree_root = _build_tree()
	_skel.get_parent().add_child(_tree)
	_tree.set(&"parameters/act_still/scale", 0.0)
	_tree.active = not frozen
	_apply_glow()


func play(action: StringName, length: float) -> void:
	if not ACTIONS.has(action) or dead:
		return
	_action = action
	_action_t = 0.0
	_action_len = maxf(length, 0.05)
	var spec: Array = ACTIONS[action]
	_act_blend.filter_enabled = not (spec[5] or (move_speed < 0.6 and not flying and not airborne and not hover))
	_tree.set(&"parameters/act_sel/transition_request", String(spec[0]))


func flash(color: Color = Color.WHITE, energy: float = 3.0) -> void:
	_flash_color = color
	_flash_energy = energy


func set_glow(color: Color, energy: float) -> void:
	_base_color = color
	_base_energy = energy


## Static copy of the current skinned pose (for after-images). Caller owns and places it.
func snapshot() -> MeshInstance3D:
	if _mesh == null or not _mesh.is_inside_tree():
		return null
	var baked := _mesh.bake_mesh_from_current_skeleton_pose()
	if baked == null:
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = baked
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func mesh_transform() -> Transform3D:
	return _mesh.global_transform if _mesh else global_transform


func start_tumble() -> void:
	tumbling = true
	_tumble_spin = Vector3(randf_range(-9.0, 9.0), randf_range(-4.0, 4.0), randf_range(-9.0, 9.0))


# --- construction -----------------------------------------------------------

func _attach(bone: StringName) -> Node3D:
	var a := BoneAttachment3D.new()
	a.bone_name = bone
	_skel.add_child(a)
	return a


func _build_gun() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.07, 0.07, 0.08)
	mat.metallic = 0.8
	mat.roughness = 0.35
	var gun := Node3D.new()
	gun.position = Vector3(0, 0.08, 0.03)
	hand_r.add_child(gun)
	for part: Array in [[Vector3(0.035, 0.2, 0.05), Vector3(0, 0.06, 0.035)], [Vector3(0.03, 0.05, 0.11), Vector3(0, -0.02, -0.01)]]:
		var mi := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = part[0]
		mi.mesh = b
		mi.position = part[1]
		mi.material_override = mat
		gun.add_child(mi)


static func _pick_mesh(skel: Skeleton3D) -> MeshInstance3D:
	var best: MeshInstance3D
	var best_v := -1
	for n in skel.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var v := 0
		for s in mi.mesh.get_surface_count():
			v += mi.mesh.surface_get_array_len(s)
		if v > best_v:
			best_v = v
			best = mi
	assert(best != null, "CharacterRig: no skinned mesh on %s" % skel.name)
	return best


static func _material(id: StringName, mesh: MeshInstance3D) -> ShaderMaterial:
	if _materials.has(id):
		return _materials[id]
	var m := ShaderMaterial.new()
	m.shader = SHADER
	var src := mesh.mesh.surface_get_material(0) as BaseMaterial3D
	if src:
		m.set_shader_parameter(&"albedo_tex", src.albedo_texture)
	m.set_shader_parameter(&"trim_mask", 1.0 if id in TRIMS else 0.0)
	m.set_shader_parameter(&"roughness_base", 0.52)
	m.set_shader_parameter(&"detail_strength", 0.4 if id in TRIMS else 0.32)
	m.set_shader_parameter(&"skin_softness", 0.2)
	_materials[id] = m
	return m


static func _get_library() -> AnimationLibrary:
	if _library:
		return _library
	var src := (load(ANIMS_PATH) as PackedScene).instantiate()
	var player := src.find_children("*", "AnimationPlayer")[0] as AnimationPlayer
	_library = AnimationLibrary.new()
	for n in player.get_animation_list():
		if n == &"RESET":
			continue
		var a := player.get_animation(n).duplicate(true) as Animation
		for i in range(a.get_track_count() - 1, -1, -1):
			var path := String(a.track_get_path(i))
			var bone := path.get_slice("/", path.get_slice_count("/") - 1)
			if bone == "Armature" or a.track_get_type(i) == Animation.TYPE_SCALE_3D:
				a.remove_track(i)
				continue
			a.track_set_path(i, NodePath("Skeleton3D:" + bone))
		if n in LOOPS:
			a.loop_mode = Animation.LOOP_LINEAR
			_remove_drift(a, 0.0)
		else:
			a.loop_mode = Animation.LOOP_NONE
			_remove_drift(a, 1.0)
		_library.add_animation(n, a)
	var stand := _library.get_animation(&"idle")
	_match_hip_height(_library.get_animation(&"skydive"), stand)
	for p: StringName in POSES:
		var spec: Array = POSES[p]
		_library.add_animation(p, _sample_pose(_library.get_animation(spec[0]), spec[1], stand))
	src.free()
	return _library


## Keeps the model over its capsule. Loops (pin 0) keep the hips' sway and lose only net travel so
## cycles don't pop when they wrap; one-shots (pin 1) lose all horizontal hip travel.
static func _remove_drift(a: Animation, pin: float) -> void:
	for i in a.get_track_count():
		if a.track_get_type(i) != Animation.TYPE_POSITION_3D:
			continue
		var n := a.track_get_key_count(i)
		if n < 2:
			continue
		var first: Vector3 = a.track_get_key_value(i, 0)
		var drift: Vector3 = a.track_get_key_value(i, n - 1) - first
		for k in n:
			var v: Vector3 = a.track_get_key_value(i, k)
			var off := (v - first).lerp(drift * a.track_get_key_time(i, k) / a.length, 1.0 - pin)
			off.y = 0.0
			a.track_set_key_value(i, k, v - off)


static func _match_hip_height(a: Animation, stand: Animation) -> void:
	for i in a.get_track_count():
		if a.track_get_type(i) != Animation.TYPE_POSITION_3D:
			continue
		var s := stand.find_track(a.track_get_path(i), Animation.TYPE_POSITION_3D)
		if s < 0:
			continue
		var dy := stand.position_track_interpolate(s, 0.0).y - (a.track_get_key_value(i, 0) as Vector3).y
		for k in a.track_get_key_count(i):
			a.track_set_key_value(i, k, (a.track_get_key_value(i, k) as Vector3) + Vector3(0, dy, 0))


## Single-frame pose; hip height comes from the standing idle so jump poses don't float.
static func _sample_pose(src: Animation, t: float, stand: Animation) -> Animation:
	var a := Animation.new()
	a.length = 0.1
	a.loop_mode = Animation.LOOP_LINEAR
	for i in src.get_track_count():
		var ty := src.track_get_type(i)
		var j := a.add_track(ty)
		var path := src.track_get_path(i)
		a.track_set_path(j, path)
		if ty == Animation.TYPE_POSITION_3D:
			var s := stand.find_track(path, ty)
			var v := src.position_track_interpolate(i, t)
			if s >= 0:
				v = stand.position_track_interpolate(s, 0.0)
			a.position_track_insert_key(j, 0.0, v)
		elif ty == Animation.TYPE_ROTATION_3D:
			a.rotation_track_insert_key(j, 0.0, src.rotation_track_interpolate(i, t))
	return a


func _anim(n: StringName) -> AnimationNodeAnimation:
	var a := AnimationNodeAnimation.new()
	a.animation = StringName("%s/%s" % [LIB, n])
	return a


func _upper_blend() -> AnimationNodeBlend2:
	var b := AnimationNodeBlend2.new()
	b.filter_enabled = true
	for bone in UPPER_BONES:
		b.set_filter_path(NodePath("Skeleton3D:" + bone), true)
	return b


func _build_tree() -> AnimationNodeBlendTree:
	var bt := AnimationNodeBlendTree.new()

	var loco := AnimationNodeBlendSpace1D.new()
	loco.min_space = 0.0
	loco.max_space = RUN_SPEED
	loco.add_blend_point(_anim(&"idle_combat" if combat_idle else &"idle"), 0.0, -1, &"idle")
	loco.add_blend_point(_anim(&"walk"), WALK_SPEED, -1, &"walk")
	loco.add_blend_point(_anim(&"run"), RUN_SPEED, -1, &"run")
	bt.add_node(&"loco", loco)
	bt.add_node(&"loco_scale", AnimationNodeTimeScale.new())
	bt.connect_node(&"loco_scale", 0, &"loco")

	var fly := AnimationNodeBlendSpace1D.new()
	fly.add_blend_point(_anim(&"air"), 0.0, -1, &"hover")
	fly.add_blend_point(_anim(&"skydive"), 1.0, -1, &"dive")
	bt.add_node(&"fly", fly)

	bt.add_node(&"tumble_anim", _anim(&"skydive"))
	bt.add_node(&"tumble", AnimationNodeTimeScale.new())
	bt.connect_node(&"tumble", 0, &"tumble_anim")

	var base := AnimationNodeTransition.new()
	base.xfade_time = 0.2
	for s in BASE_STATES:
		base.add_input(s)
	bt.add_node(&"base", base)
	bt.add_node(&"air", _anim(&"air"))
	bt.add_node(&"struggle", _anim(&"struggle"))
	bt.add_node(&"dead", _anim(&"death"))
	var sources: Array[StringName] = [&"loco_scale", &"air", &"fly", &"struggle", &"tumble", &"dead"]
	for i in sources.size():
		bt.connect_node(&"base", i, sources[i])

	var overlays: Array[StringName] = [&"aim_gun", &"aim", &"hold", &"shield", &"channel"]
	var ov_sel := AnimationNodeTransition.new()
	ov_sel.xfade_time = 0.15
	for p in overlays:
		ov_sel.add_input(p)
		bt.add_node(StringName("ov_" + p), _anim(p))
	bt.add_node(&"ov_sel", ov_sel)
	for i in overlays.size():
		bt.connect_node(&"ov_sel", i, StringName("ov_" + overlays[i]))
	bt.add_node(&"overlay", _upper_blend())
	bt.connect_node(&"overlay", 0, &"base")
	bt.connect_node(&"overlay", 1, &"ov_sel")

	var act_sel := AnimationNodeTransition.new()
	act_sel.xfade_time = 0.0
	var clips: Array[StringName] = []
	for a: StringName in ACTIONS:
		var clip: StringName = ACTIONS[a][0]
		if clip not in clips:
			clips.append(clip)
			act_sel.add_input(clip)
			bt.add_node(StringName("act_" + clip), _anim(clip))
	bt.add_node(&"act_sel", act_sel)
	for i in clips.size():
		bt.connect_node(&"act_sel", i, StringName("act_" + clips[i]))
	var hold_time := AnimationNodeTimeScale.new()
	bt.add_node(&"act_still", hold_time)
	bt.connect_node(&"act_still", 0, &"act_sel")
	bt.add_node(&"act_seek", AnimationNodeTimeSeek.new())
	bt.connect_node(&"act_seek", 0, &"act_still")

	_act_blend = _upper_blend()
	bt.add_node(&"act", _act_blend)
	bt.connect_node(&"act", 0, &"overlay")
	bt.connect_node(&"act", 1, &"act_seek")
	bt.connect_node(&"output", 0, &"act")
	return bt


# --- per frame --------------------------------------------------------------

func _process(delta: float) -> void:
	_time += delta
	_update_emission(delta)
	if ragdolling or frozen:
		return
	if dead and _base == &"dead_frozen":
		return
	_update_base()
	_update_overlay(delta)
	_update_action(delta)
	_update_root(delta)


func _update_base() -> void:
	var st: StringName = &"ground"
	if dead:
		st = &"dead"
	elif struggle:
		st = &"struggle"
	elif tumbling:
		st = &"tumble"
	elif flying:
		st = &"fly"
	elif airborne or hover:
		st = &"air"
	if st != _base:
		_base = st
		_tree.set(&"parameters/base/transition_request", String(st))
	_tree.set(&"parameters/loco/blend_position", clampf(move_speed, 0.0, RUN_SPEED))
	_tree.set(&"parameters/loco_scale/scale", clampf(move_speed / RUN_SPEED, 1.0, 2.4))
	_tree.set(&"parameters/fly/blend_position", fly_ratio)
	_tree.set(&"parameters/tumble/scale", 1.8)


func _update_overlay(delta: float) -> void:
	var ov: StringName = &""
	var goal := 1.0
	if not dead and not struggle and not tumbling:
		if shielding:
			ov = &"shield"
		elif holding:
			ov = &"hold"
		elif aiming:
			ov = &"aim_gun" if has_gun else &"aim"
		elif channel > 0.0:
			ov = &"channel"
			goal = minf(channel * 3.0, 1.0)
	if ov == &"":
		goal = 0.0
	elif ov != _overlay:
		_overlay = ov
		_tree.set(&"parameters/ov_sel/transition_request", String(ov))
	_overlay_w = move_toward(_overlay_w, goal, delta * 8.0)
	_tree.set(&"parameters/overlay/blend_amount", _overlay_w)


func _update_action(delta: float) -> void:
	var goal := 0.0
	if _action != &"":
		_action_t += delta
		var k := _action_t / _action_len
		if k >= 1.0 or dead or tumbling or struggle:
			_action = &""
		else:
			var spec: Array = ACTIONS[_action]
			var kk: float = spec[4]
			var t: float
			if k < kk:
				t = lerpf(spec[1], spec[2], k / kk)
			else:
				t = lerpf(spec[2], spec[3], (k - kk) / (1.0 - kk))
			_tree.set(&"parameters/act_seek/seek_request", t)
			goal = 1.0
	_act_w = move_toward(_act_w, goal, delta * (14.0 if _action != &"" else 6.0))
	_tree.set(&"parameters/act/blend_amount", _act_w)


func _update_root(delta: float) -> void:
	var goal := Vector3.ZERO
	var goal_y := PIVOT
	if dead:
		tumbling = false
	elif tumbling:
		_tumble_rot += _tumble_spin * delta
		visual_root.rotation = _tumble_rot
		visual_root.position.y = PIVOT
		return
	elif flying:
		var tilt := lerpf(-6.0, -20.0, fly_ratio)
		if _action != &"" or holding or channel > 0.0 or shielding:
			tilt *= 0.25
		goal = Vector3(deg_to_rad(tilt), 0, 0)
	elif hover:
		goal_y += 0.55 + sin(_time * 2.4) * 0.12
	if dodging:
		goal.x = deg_to_rad(-28.0)
		goal_y -= 0.12
	_tumble_rot = Vector3.ZERO
	var t := 1.0 - exp(-(22.0 if dodging else 8.0) * delta)
	visual_root.rotation = Vector3(
		lerp_angle(visual_root.rotation.x, goal.x, t),
		lerp_angle(visual_root.rotation.y, goal.y, t),
		lerp_angle(visual_root.rotation.z, goal.z, t))
	visual_root.position.y = lerpf(visual_root.position.y, goal_y, t)


func _apply_glow() -> void:
	if not _mesh:
		return
	var has_glow := glow_color.a > 0.0
	_mesh.set_instance_shader_parameter(&"trim_color", glow_color if has_glow else Color.WHITE)
	_mesh.set_instance_shader_parameter(&"trim_energy", 2.4 if has_glow else 0.0)


func _update_emission(delta: float) -> void:
	if not _mesh:
		return
	_flash_energy = maxf(_flash_energy - delta * 18.0, 0.0)
	var rim := _base_color
	var rim_e := _base_energy * 2.5
	if rim_e < 0.01 and glow_color.a > 0.0 and character not in TRIMS:
		rim = glow_color
		rim_e = 0.6
	_mesh.set_instance_shader_parameter(&"rim_color", rim)
	_mesh.set_instance_shader_parameter(&"rim_energy", rim_e)
	_mesh.set_instance_shader_parameter(&"flash_color", _flash_color)
	_mesh.set_instance_shader_parameter(&"flash_energy", _flash_energy)


# --- ragdoll ----------------------------------------------------------------

## Starts (or kicks) the ragdoll. False when the global cap is reached; the death clip plays instead.
func ragdoll(vel: Vector3) -> bool:
	if ragdolling:
		for b in _bones:
			b.linear_velocity += vel
		_rag_still = 0.0
		return true
	if _active_ragdolls >= MAX_RAGDOLLS or not is_inside_tree():
		return false
	if not _sim:
		_build_ragdoll()
	_tree.active = false
	ragdolling = true
	_active_ragdolls += 1
	_rag_time = 0.0
	_rag_still = 0.0
	_sim.active = true
	_sim.physical_bones_start_simulation()
	var spin := Vector3(randf_range(-3, 3), randf_range(-2, 2), randf_range(-3, 3))
	for b in _bones:
		b.linear_velocity = vel
		b.angular_velocity = spin
	return true


func ragdoll_hips() -> Vector3:
	return _bone_world(_bones[0]).origin if ragdolling else global_position


## Settles the ragdoll into a static pose; the owner moves itself under the hips first.
func end_ragdoll() -> void:
	if not ragdolling:
		return
	ragdoll_settled.emit(ragdoll_hips())
	var inv := _skel.global_transform.affine_inverse()
	var sim_pose: Dictionary[int, Transform3D] = {}
	for b in _bones:
		sim_pose[b.get_bone_id()] = inv * _bone_world(b)
	_sim.physical_bones_stop_simulation()
	_sim.active = false
	var n := _skel.get_bone_count()
	var globals: Array[Transform3D] = []
	globals.resize(n)
	for i in n:
		var p := _skel.get_bone_parent(i)
		var parent_g := globals[p] if p >= 0 else Transform3D.IDENTITY
		globals[i] = sim_pose[i] if sim_pose.has(i) else parent_g * _skel.get_bone_pose(i)
	for i in n:
		var p := _skel.get_bone_parent(i)
		var local := globals[i] if p < 0 else globals[p].affine_inverse() * globals[i]
		_skel.set_bone_pose(i, local.orthonormalized())
	ragdolling = false
	_active_ragdolls -= 1
	_base = &"dead_frozen"


func _bone_world(b: PhysicalBone3D) -> Transform3D:
	return b.global_transform * b.body_offset.affine_inverse()


func _physics_process(delta: float) -> void:
	if not ragdolling:
		return
	_rag_time += delta
	var fastest := 0.0
	for b in _bones:
		fastest = maxf(fastest, b.linear_velocity.length())
	_rag_still = _rag_still + delta if fastest < 0.35 else 0.0
	if (_rag_time > 0.8 and _rag_still > 0.3) or _rag_time > 5.0:
		end_ragdoll()


func _exit_tree() -> void:
	if ragdolling:
		ragdolling = false
		_active_ragdolls -= 1


func _build_ragdoll() -> void:
	_sim = PhysicalBoneSimulator3D.new()
	_sim.active = false
	_skel.add_child(_sim)
	for spec in RAGDOLL:
		var bi := _skel.find_bone(spec[0])
		var ti := _skel.find_bone(spec[1])
		var tip := _skel.get_bone_global_rest(bi).affine_inverse() * _skel.get_bone_global_rest(ti).origin
		var half := tip.length() * 0.5
		var up := Vector3.UP if not Vector3.UP.cross(tip).is_zero_approx() else Vector3.BACK
		var pb := PhysicalBone3D.new()
		pb.name = String(spec[0])
		pb.bone_name = String(spec[0])
		var body := Transform3D(Basis.looking_at(tip, up), Vector3.ZERO)
		body.origin = body.basis * Vector3(0, 0, -half)
		pb.body_offset = body
		pb.joint_offset = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, 0, half))
		pb.joint_type = PhysicalBone3D.JOINT_TYPE_NONE if bi == 0 else PhysicalBone3D.JOINT_TYPE_CONE
		pb.mass = spec[3]
		pb.friction = 0.9
		pb.linear_damp = 0.3
		pb.angular_damp = 3.0
		pb.collision_layer = 0
		pb.collision_mask = 1 | 8
		var r: float = spec[2]
		var cap := CapsuleShape3D.new()
		cap.radius = r
		cap.height = maxf(tip.length(), r * 2.0 + 0.01)
		var cs := CollisionShape3D.new()
		cs.shape = cap
		cs.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO)
		pb.add_child(cs)
		_sim.add_child(pb)
		if bi != 0:
			pb.set(&"joint_constraints/swing_span", spec[4])
			pb.set(&"joint_constraints/twist_span", spec[5])
		_bones.append(pb)
