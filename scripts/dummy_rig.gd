class_name DummyRig
extends Node3D
## Primitive-built humanoid "test dummy" with procedural locomotion and keyframed actions.
## Model faces -Z. Owners set the state flags each frame and call play() for one-shots.

const JOINTS: Array[StringName] = [
	&"hips", &"spine", &"head", &"sh_l", &"sh_r", &"el_l", &"el_r",
	&"th_l", &"th_r", &"kn_l", &"kn_r",
]
const HIPS_Y := 0.98

var body_color := Color(0.85, 0.72, 0.3)
var limb_color := Color(0.85, 0.72, 0.3)
var joint_color := Color(0.12, 0.12, 0.14)
var accent_color := Color(0.2, 0.2, 0.25)
var glow_color := Color(0, 0, 0, 0)
var hat := false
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
var frozen := false

var joints: Dictionary[StringName, Node3D] = {}
var hand_l: Node3D
var hand_r: Node3D
var visual_root: Node3D

var _rot: Dictionary[StringName, Vector3] = {}
var _poses: Dictionary[StringName, Dictionary] = {}
var _phase := 0.0
var _time := 0.0
var _action: StringName = &""
var _action_t := 0.0
var _action_len := 1.0
var _drop := 0.0
var _materials: Array[StandardMaterial3D] = []
static var _mesh_cache: Dictionary[String, Mesh] = {}
var _base_emission := Color(0, 0, 0)
var _base_energy := 0.0
var _flash_energy := 0.0
var _flash_color := Color.WHITE
var _tumble_spin := Vector3.ZERO
var _tumble_rot := Vector3.ZERO


func _ready() -> void:
	_define_poses()
	_build()
	for j in JOINTS:
		_rot[j] = Vector3.ZERO


func play(action: StringName, length: float) -> void:
	_action = action
	_action_t = 0.0
	_action_len = maxf(length, 0.05)


func flash(color: Color = Color.WHITE, energy: float = 3.0) -> void:
	_flash_color = color
	_flash_energy = energy


func set_glow(color: Color, energy: float) -> void:
	_base_emission = color
	_base_energy = energy


func start_tumble() -> void:
	tumbling = true
	_tumble_spin = Vector3(randf_range(-9.0, 9.0), randf_range(-4.0, 4.0), randf_range(-9.0, 9.0))


# --- construction -----------------------------------------------------------

func _mat(c: Color, track: bool = true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.55
	m.emission_enabled = true
	m.emission = Color.BLACK
	if track:
		_materials.append(m)
	return m


func _joint(jname: StringName, parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = String(jname)
	n.position = pos
	parent.add_child(n)
	joints[jname] = n
	return n


func _mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	if mesh.get_aabb().get_longest_axis_size() < 0.3:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _box(size: Vector3) -> BoxMesh:
	var key := "b%s" % size
	if not _mesh_cache.has(key):
		var b := BoxMesh.new()
		b.size = size
		_mesh_cache[key] = b
	return _mesh_cache[key]


func _sphere(r: float) -> SphereMesh:
	return Fx.low_sphere(r, 12)


func _capsule(r: float, h: float) -> CapsuleMesh:
	var key := "c%s_%s" % [r, h]
	if not _mesh_cache.has(key):
		var c := CapsuleMesh.new()
		c.radius = r
		c.height = maxf(h, r * 2.0)
		c.radial_segments = 10
		c.rings = 2
		_mesh_cache[key] = c
	return _mesh_cache[key]


func _build() -> void:
	visual_root = Node3D.new()
	add_child(visual_root)
	var body := _mat(body_color)
	var limb := _mat(limb_color)
	var jm := _mat(joint_color)
	var accent := _mat(accent_color)
	var glow: StandardMaterial3D = null
	if glow_color.a > 0.0:
		glow = _mat(glow_color, false)
		glow.emission = glow_color
		glow.emission_energy_multiplier = 3.0

	var hips := _joint(&"hips", visual_root, Vector3(0, HIPS_Y, 0))
	_mesh(hips, _box(Vector3(0.36, 0.2, 0.23)), accent, Vector3.ZERO)
	var spine := _joint(&"spine", hips, Vector3(0, 0.08, 0))
	_mesh(spine, _box(Vector3(0.46, 0.54, 0.26)), body, Vector3(0, 0.3, 0))
	_mesh(spine, _box(Vector3(0.3, 0.18, 0.04)), jm, Vector3(0, 0.38, -0.14))
	if glow:
		_mesh(spine, _box(Vector3(0.48, 0.05, 0.28)), glow, Vector3(0, 0.12, 0))
		_mesh(spine, _sphere(0.06), glow, Vector3(0, 0.4, -0.15))
	var head := _joint(&"head", spine, Vector3(0, 0.6, 0))
	_mesh(head, _capsule(0.06, 0.16), jm, Vector3(0, 0.03, 0))
	_mesh(head, _sphere(0.145), limb, Vector3(0, 0.18, 0))
	var visor_mat: Material = glow if glow else jm
	_mesh(head, _box(Vector3(0.2, 0.05, 0.05)), visor_mat, Vector3(0, 0.2, -0.125))
	if hat:
		var cap := CylinderMesh.new()
		cap.top_radius = 0.16
		cap.bottom_radius = 0.155
		cap.height = 0.1
		_mesh(head, cap, accent, Vector3(0, 0.3, 0))
		_mesh(head, _box(Vector3(0.22, 0.03, 0.14)), accent, Vector3(0, 0.27, -0.14))

	for side: int in [-1, 1]:
		var sfx := "_r" if side > 0 else "_l"
		var sh := _joint(StringName("sh" + sfx), spine, Vector3(side * 0.3, 0.5, 0))
		_mesh(sh, _sphere(0.075), jm, Vector3.ZERO)
		_mesh(sh, _capsule(0.068, 0.34), body, Vector3(0, -0.16, 0))
		var el := _joint(StringName("el" + sfx), sh, Vector3(0, -0.32, 0))
		_mesh(el, _sphere(0.058), jm, Vector3.ZERO)
		_mesh(el, _capsule(0.058, 0.3), limb, Vector3(0, -0.15, 0))
		var hand := Node3D.new()
		hand.position = Vector3(0, -0.32, 0)
		el.add_child(hand)
		_mesh(hand, _sphere(0.072), jm, Vector3.ZERO)
		if side > 0:
			hand_r = hand
		else:
			hand_l = hand

		var th := _joint(StringName("th" + sfx), hips, Vector3(side * 0.11, -0.06, 0))
		_mesh(th, _sphere(0.085), jm, Vector3.ZERO)
		_mesh(th, _capsule(0.085, 0.46), accent, Vector3(0, -0.22, 0))
		var kn := _joint(StringName("kn" + sfx), th, Vector3(0, -0.45, 0))
		_mesh(kn, _sphere(0.068), jm, Vector3.ZERO)
		_mesh(kn, _capsule(0.068, 0.42), accent, Vector3(0, -0.21, 0))
		_mesh(kn, _box(Vector3(0.13, 0.08, 0.26)), jm, Vector3(0, -0.45, -0.05))

	if has_gun:
		_mesh(hand_r, _box(Vector3(0.05, 0.24, 0.1)), _mat(Color(0.05, 0.05, 0.05), false), Vector3(0, -0.1, -0.02))


# --- poses ------------------------------------------------------------------

static func _d(x: float, y: float = 0.0, z: float = 0.0) -> Vector3:
	return Vector3(deg_to_rad(x), deg_to_rad(y), deg_to_rad(z))


func _define_poses() -> void:
	_poses[&"push_wind"] = {
		&"spine": _d(8, 28), &"head": _d(0, -20), &"sh_l": _d(55, 0, -15), &"sh_r": _d(55, 0, 15),
		&"el_l": _d(125), &"el_r": _d(125), &"th_l": _d(10), &"kn_l": _d(-25), &"th_r": _d(-5), &"kn_r": _d(-25),
		&"drop": Vector3(-0.08, 0, 0),
	}
	_poses[&"push_thrust"] = {
		&"spine": _d(-14, -8), &"head": _d(6, 6), &"sh_l": _d(90, 0, 10), &"sh_r": _d(90, 0, -10),
		&"el_l": _d(0), &"el_r": _d(0), &"th_l": _d(32), &"kn_l": _d(-25), &"th_r": _d(-22), &"kn_r": _d(-10),
		&"drop": Vector3(-0.1, 0, 0),
	}
	_poses[&"grab_reach"] = {
		&"spine": _d(-6, -22), &"head": _d(0, 12), &"sh_r": _d(96, 0, -4), &"el_r": _d(4),
		&"sh_l": _d(20, 0, -30), &"el_l": _d(40),
	}
	_poses[&"hold"] = {
		&"spine": _d(4, -12), &"head": _d(-5, 8), &"sh_r": _d(128, 0, -6), &"el_r": _d(22),
		&"sh_l": _d(35, 0, -35), &"el_l": _d(50),
	}
	_poses[&"throw_wind"] = {
		&"spine": _d(6, 38), &"head": _d(0, -25), &"sh_r": _d(-40, 0, 35), &"el_r": _d(95),
		&"sh_l": _d(70, 0, -10), &"el_l": _d(20), &"th_l": _d(18), &"kn_l": _d(-20),
	}
	_poses[&"throw_release"] = {
		&"spine": _d(-16, -32), &"head": _d(8, 20), &"sh_r": _d(105, 0, -12), &"el_r": _d(0),
		&"sh_l": _d(-10, 0, -30), &"el_l": _d(30), &"th_l": _d(34), &"kn_l": _d(-28), &"th_r": _d(-25), &"kn_r": _d(-12),
	}
	_poses[&"lift_low"] = {
		&"spine": _d(-14), &"head": _d(10), &"sh_l": _d(12, 0, -18), &"sh_r": _d(12, 0, 18),
		&"el_l": _d(25), &"el_r": _d(25), &"th_l": _d(35), &"th_r": _d(35), &"kn_l": _d(-60), &"kn_r": _d(-60),
		&"drop": Vector3(-0.2, 0, 0),
	}
	_poses[&"lift_high"] = {
		&"spine": _d(14), &"head": _d(-25), &"sh_l": _d(165, 0, -25), &"sh_r": _d(165, 0, 25),
		&"el_l": _d(10), &"el_r": _d(10), &"th_l": _d(4), &"th_r": _d(4), &"kn_l": _d(-6), &"kn_r": _d(-6),
	}
	_poses[&"slam_up"] = {
		&"spine": _d(12), &"head": _d(-10), &"sh_l": _d(175, 0, -12), &"sh_r": _d(175, 0, 12),
		&"el_l": _d(35), &"el_r": _d(35), &"th_l": _d(40), &"kn_l": _d(-70), &"th_r": _d(15), &"kn_r": _d(-40),
	}
	_poses[&"slam_down"] = {
		&"spine": _d(-48), &"head": _d(25), &"sh_l": _d(55, 0, -12), &"sh_r": _d(55, 0, 12),
		&"el_l": _d(10), &"el_r": _d(10), &"th_l": _d(75), &"kn_l": _d(-105), &"th_r": _d(5), &"kn_r": _d(-95),
		&"drop": Vector3(-0.45, 0, 0),
	}
	_poses[&"shield"] = {
		&"spine": _d(-6), &"sh_l": _d(82, 0, 28), &"sh_r": _d(82, 0, -28), &"el_l": _d(75), &"el_r": _d(75),
		&"th_l": _d(15), &"kn_l": _d(-25), &"th_r": _d(-10), &"kn_r": _d(-20), &"drop": Vector3(-0.08, 0, 0),
	}
	_poses[&"punch_wind"] = {
		&"spine": _d(4, 32), &"sh_r": _d(40, 0, 12), &"el_r": _d(135), &"sh_l": _d(65, 0, -10), &"el_l": _d(115),
		&"th_l": _d(15), &"kn_l": _d(-20),
	}
	_poses[&"punch_hit"] = {
		&"spine": _d(-12, -32), &"sh_r": _d(94, 0, -6), &"el_r": _d(0), &"sh_l": _d(55, 0, -10), &"el_l": _d(120),
		&"th_l": _d(30), &"kn_l": _d(-20), &"th_r": _d(-20), &"kn_r": _d(-8),
	}
	_poses[&"aim"] = {
		&"spine": _d(0, -8), &"sh_r": _d(90, 0, 0), &"el_r": _d(0), &"sh_l": _d(84, 0, 28), &"el_l": _d(32),
	}
	_poses[&"recoil"] = {
		&"spine": _d(6, -8), &"sh_r": _d(112, 0, 0), &"el_r": _d(15), &"sh_l": _d(100, 0, 28), &"el_l": _d(40),
	}
	_poses[&"cast_wind"] = {
		&"spine": _d(8, 30), &"sh_r": _d(140, 0, 35), &"el_r": _d(70), &"sh_l": _d(30, 0, -40), &"el_l": _d(30),
	}
	_poses[&"cast"] = {
		&"spine": _d(-12, -18), &"sh_r": _d(92, 0, -5), &"el_r": _d(0), &"sh_l": _d(30, 0, -45), &"el_l": _d(20),
		&"th_l": _d(25), &"kn_l": _d(-20),
	}
	_poses[&"hurt"] = {
		&"spine": _d(18), &"head": _d(-20), &"sh_l": _d(-15, 0, -40), &"sh_r": _d(-15, 0, 40),
		&"el_l": _d(30), &"el_r": _d(30), &"kn_l": _d(-25), &"kn_r": _d(-15),
	}


func _keys(k: float, times: Array[float], names: Array[StringName]) -> Dictionary:
	var i := 0
	while i < times.size() - 2 and k >= times[i + 1]:
		i += 1
	var a: Dictionary = _poses[names[i]]
	var b: Dictionary = _poses[names[i + 1]]
	var span := maxf(times[i + 1] - times[i], 0.0001)
	var t := clampf((k - times[i]) / span, 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	var out := {}
	for key: StringName in a:
		var va: Vector3 = a[key]
		var vb: Vector3 = b.get(key, va)
		out[key] = va.lerp(vb, t)
	for key: StringName in b:
		if not out.has(key):
			var vb2: Vector3 = b[key]
			out[key] = vb2
	return out


func _action_pose(a: StringName, k: float) -> Dictionary:
	match a:
		&"push":
			return _keys(k, [0.0, 0.22, 1.0], [&"push_wind", &"push_thrust", &"push_thrust"])
		&"grab":
			return _keys(k, [0.0, 0.4, 1.0], [&"grab_reach", &"grab_reach", &"hold"])
		&"throw":
			return _keys(k, [0.0, 0.3, 1.0], [&"throw_wind", &"throw_release", &"throw_release"])
		&"lift":
			return _keys(k, [0.0, 0.25, 0.55, 1.0], [&"lift_low", &"lift_low", &"lift_high", &"lift_high"])
		&"slam":
			return _keys(k, [0.0, 0.1, 1.0], [&"slam_up", &"slam_down", &"slam_down"])
		&"punch":
			return _keys(k, [0.0, 0.45, 0.6, 1.0], [&"punch_wind", &"punch_wind", &"punch_hit", &"punch_hit"])
		&"shoot":
			return _keys(k, [0.0, 0.25, 1.0], [&"recoil", &"aim", &"aim"])
		&"cast":
			return _keys(k, [0.0, 0.55, 0.7, 1.0], [&"cast_wind", &"cast_wind", &"cast", &"cast"])
		&"hurt":
			return _keys(k, [0.0, 1.0], [&"hurt", &"hurt"])
	return {}


func _overlay(target: Dictionary, pose: Dictionary, w: float) -> void:
	for key: StringName in pose:
		var v: Vector3 = pose[key]
		var cur: Vector3 = target.get(key, Vector3.ZERO)
		target[key] = cur.lerp(v, w)


func _base_pose(delta: float) -> Dictionary:
	var p := {}
	if dead:
		p[&"spine"] = _d(12)
		p[&"head"] = _d(-15, 20)
		p[&"sh_l"] = _d(15, 0, -75)
		p[&"sh_r"] = _d(-10, 0, 80)
		p[&"el_l"] = _d(25)
		p[&"el_r"] = _d(10)
		p[&"th_l"] = _d(12, 0, -10)
		p[&"th_r"] = _d(-5, 0, 6)
		p[&"kn_l"] = _d(-30)
		p[&"kn_r"] = _d(-10)
		return p
	if tumbling or struggle:
		var f := 13.0 if tumbling else 9.0
		var s := sin(_time * f)
		var c := cos(_time * f * 1.3)
		p[&"spine"] = _d(15 * s)
		p[&"head"] = _d(-20 * c)
		p[&"sh_l"] = _d(60 + 60 * s, 0, -70 + 20 * c)
		p[&"sh_r"] = _d(60 - 60 * c, 0, 70 - 20 * s)
		p[&"el_l"] = _d(40 + 30 * c)
		p[&"el_r"] = _d(40 + 30 * s)
		p[&"th_l"] = _d(40 * s + 20)
		p[&"th_r"] = _d(-40 * s + 20)
		p[&"kn_l"] = _d(-50 - 30 * c)
		p[&"kn_r"] = _d(-50 + 30 * c)
		return p
	if flying:
		var r := fly_ratio
		var bob := sin(_time * 2.2)
		p[&"spine"] = _d(lerpf(4, -6, r))
		p[&"head"] = _d(lerpf(0, -45, r))
		p[&"sh_l"] = _d(lerpf(10, -25, r), 0, lerpf(-35, -12, r) + bob * 4)
		p[&"sh_r"] = _d(lerpf(10, -25, r), 0, lerpf(35, 12, r) - bob * 4)
		p[&"el_l"] = _d(lerpf(25, 5, r))
		p[&"el_r"] = _d(lerpf(25, 5, r))
		p[&"th_l"] = _d(lerpf(18, -6, r) + bob * 5)
		p[&"th_r"] = _d(lerpf(5, -2, r) - bob * 5)
		p[&"kn_l"] = _d(lerpf(-40, -10, r))
		p[&"kn_r"] = _d(lerpf(-20, -6, r))
	elif airborne:
		p[&"spine"] = _d(-6)
		p[&"sh_l"] = _d(35, 0, -55)
		p[&"sh_r"] = _d(35, 0, 55)
		p[&"el_l"] = _d(30)
		p[&"el_r"] = _d(30)
		p[&"th_l"] = _d(45)
		p[&"kn_l"] = _d(-75)
		p[&"th_r"] = _d(8)
		p[&"kn_r"] = _d(-35)
	else:
		var amp := clampf(move_speed / 7.0, 0.0, 1.35)
		_phase += delta * (2.0 + move_speed * 1.3)
		var s := sin(_phase)
		var c := cos(_phase)
		var breathe := sin(_time * 2.0) * (1.0 - minf(amp, 1.0))
		p[&"spine"] = _d(-9.0 * amp + 2.0 * breathe, 9.0 * amp * s)
		p[&"head"] = _d(5.0 * amp, -6.0 * amp * s)
		p[&"sh_l"] = _d(-42.0 * amp * s + 4.0, 0, -8)
		p[&"sh_r"] = _d(42.0 * amp * s + 4.0, 0, 8)
		p[&"el_l"] = _d(15.0 + 65.0 * amp)
		p[&"el_r"] = _d(15.0 + 65.0 * amp)
		p[&"th_l"] = _d(46.0 * amp * s)
		p[&"th_r"] = _d(-46.0 * amp * s)
		p[&"kn_l"] = _d(-(4.0 + 80.0 * amp * maxf(0.0, c)))
		p[&"kn_r"] = _d(-(4.0 + 80.0 * amp * maxf(0.0, -c)))
		p[&"drop"] = Vector3(-0.05 * amp + 0.04 * amp * absf(sin(_phase * 2.0)), 0, 0)
		if hover:
			p[&"th_l"] = _d(10)
			p[&"th_r"] = _d(-4)
			p[&"kn_l"] = _d(-30)
			p[&"kn_r"] = _d(-15)
			p[&"drop"] = Vector3.ZERO

	if aiming:
		_overlay(p, _poses[&"aim"], 1.0)
	if holding:
		_overlay(p, _poses[&"hold"], 1.0)
	if shielding:
		_overlay(p, _poses[&"shield"], 1.0)
	if channel > 0.0:
		var wind: Dictionary = _poses[&"push_wind"]
		_overlay(p, wind, minf(channel * 3.0, 1.0))
		var jitter := channel * 0.06
		var sl: Vector3 = p[&"sh_l"]
		var sr: Vector3 = p[&"sh_r"]
		p[&"sh_l"] = sl + Vector3(randf_range(-jitter, jitter), 0, randf_range(-jitter, jitter))
		p[&"sh_r"] = sr + Vector3(randf_range(-jitter, jitter), 0, randf_range(-jitter, jitter))
	return p


func _process(delta: float) -> void:
	_time += delta
	if frozen and not dead:
		_update_emission(delta)
		return
	var target := _base_pose(delta)
	if _action != &"":
		_action_t += delta
		var k := _action_t / _action_len
		if k >= 1.0 or dead or tumbling:
			_action = &""
		else:
			var w := clampf((1.0 - k) / 0.25, 0.0, 1.0)
			_overlay(target, _action_pose(_action, k), w)

	var rate := 22.0 if (_action != &"" or tumbling or struggle) else 11.0
	if dead:
		rate = 8.0
	var t := 1.0 - exp(-rate * delta)
	for j in JOINTS:
		var cur: Vector3 = _rot[j]
		var goal: Vector3 = target.get(j, Vector3.ZERO)
		cur = cur.lerp(goal, t)
		_rot[j] = cur
		joints[j].rotation = cur
	var drop: Vector3 = target.get(&"drop", Vector3.ZERO)
	_drop = lerpf(_drop, drop.x, t)
	var bob := 0.0
	if hover and not dead and not tumbling:
		bob = 0.55 + sin(_time * 2.4) * 0.12
	joints[&"hips"].position = Vector3(0, HIPS_Y + _drop + bob, 0)

	_update_root(delta)
	_update_emission(delta)


func _update_root(delta: float) -> void:
	var goal := Vector3.ZERO
	var goal_y := 0.0
	if dead:
		goal = Vector3(deg_to_rad(88.0), 0, 0)
		goal_y = 0.16
		tumbling = false
	elif tumbling:
		_tumble_rot += _tumble_spin * delta
		visual_root.rotation = _tumble_rot
		visual_root.position.y = 0.6
		return
	elif flying:
		var tilt := lerpf(-8.0, -72.0, fly_ratio)
		if _action != &"" or holding or channel > 0.0 or shielding:
			tilt *= 0.25
		goal = Vector3(deg_to_rad(tilt), 0, 0)
		goal_y = 0.9 * absf(sin(goal.x))
	_tumble_rot = Vector3.ZERO
	var t := 1.0 - exp(-8.0 * delta)
	visual_root.rotation = Vector3(
		lerp_angle(visual_root.rotation.x, goal.x, t),
		lerp_angle(visual_root.rotation.y, goal.y, t),
		lerp_angle(visual_root.rotation.z, goal.z, t))
	visual_root.position.y = lerpf(visual_root.position.y, goal_y, t)


func _update_emission(delta: float) -> void:
	_flash_energy = maxf(_flash_energy - delta * 18.0, 0.0)
	var energy := _base_energy
	var color := _base_emission
	if _flash_energy > _base_energy:
		energy = _flash_energy
		color = _flash_color
	for m in _materials:
		m.emission = color
		m.emission_energy_multiplier = energy
