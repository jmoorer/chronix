class_name CryoPowers
extends Powers
## Cryokinesis: shards/lance, freeze ray, glacial spikes, frost slam, ice walls. Cold builds to FREEZE;
## hard hits on frozen enemies SHATTER them (handled in Enemy.take_damage).

const ICE := Color(0.7, 0.95, 1.0)
const MAX_WALLS := 2

var _beam: MeshInstance3D
var _beam_tick := 0.0
var _mist := 0.0
var _walls: Array[StaticBody3D] = []
var _deep_cd := 0.0
var _ice_mat: StandardMaterial3D


func _init() -> void:
	color = ICE
	cooldown_max = {&"push": 0.3, &"grab": 0.0, &"fly": 0.3, &"lift": 4.0, &"slam": 2.5, &"shield": 5.0}


func _ready() -> void:
	super()
	_ice_mat = StandardMaterial3D.new()
	_ice_mat.albedo_color = Color(0.72, 0.92, 1.0, 0.7)
	_ice_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ice_mat.roughness = 0.05
	_ice_mat.metallic = 0.2
	_ice_mat.emission_enabled = true
	_ice_mat.emission = Color(0.5, 0.85, 1.0)
	_ice_mat.emission_energy_multiplier = 0.35


func _exit_tree() -> void:
	if is_instance_valid(_beam):
		_beam.queue_free()


# --- LMB: shards / lance ---------------------------------------------------------

func _fire_push(c: float) -> void:
	var mult := _mult()
	add_strain(6.0 + 14.0 * c)
	cooldowns[&"push"] = cooldown_max[&"push"]
	_aim_timer = 1.2
	var origin := hand_pos()
	var dir := player.aim_dir_from(origin)
	player.rig.play(&"push", 0.45)
	if c < 0.5:
		var count := 5 if Progress.level >= 4 else 3
		var side := dir.cross(Vector3.UP).normalized()
		for i in count:
			var off := (i - (count - 1) * 0.5) * 0.045
			var p := _projectile(Projectile.Kind.ICE, origin, (dir + side * off).normalized() * 62.0, 8.0 * mult)
			p.on_hit_enemy = func(e: Enemy, _pos: Vector3) -> void:
				e.take_damage(p.damage, &"ice")
				e.apply_chill(0.22)
				if not e.boss:
					e.velocity += p.velocity.normalized() * 2.0
		Sfx.play(&"catch", -4.0, 1.6)
		Fx.burst(origin, ICE, 8, 5.0, 0.07, 0.25, dir, 25.0, 0.0)
	else:
		var dmg := (25.0 + 45.0 * c) * mult
		var p := _projectile(Projectile.Kind.LANCE, origin, dir * 75.0, dmg)
		p.pierce = 3
		var tally: Array[int] = [0]
		p.on_hit_enemy = func(e: Enemy, _pos: Vector3) -> void:
			e.tk_push(p.velocity.normalized() * (10.0 + 8.0 * c) + Vector3.UP * 4.0, p.damage, &"ice")
			e.apply_chill(0.5 + 0.4 * c)
			tally[0] += 1
			if tally[0] == 2:
				Progress.register_combo("SKEWER", 20)
		Sfx.play(&"whoosh", 0.0, 1.4)
		Sfx.play(&"catch", -2.0, 0.8)
		Fx.burst(origin, ICE, 18, 9.0, 0.1, 0.35, dir, 20.0, 0.0)
		Fx.shake(0.2)
		Fx.fov_kick(6.0)
	Progress.add_xp(1 + int(c * 3.0))


func _projectile(k: Projectile.Kind, origin: Vector3, vel: Vector3, dmg: float) -> Projectile:
	var p := Projectile.new()
	p.kind = k
	p.velocity = vel
	p.damage = dmg
	p.from_enemy = false
	p.life = 2.0
	player.get_parent().add_child(p)
	p.global_position = origin
	return p


# --- RMB: freeze ray -------------------------------------------------------------

func _handle_grab() -> void:
	pass


func _update_hold(delta: float) -> void:
	var want := Input.is_action_pressed(&"grab") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
		and can_use(&"grab") and not charging
	if want != beaming:
		beaming = want
		player.rig.aiming = want
		if want:
			if _beam == null:
				_beam = Fx.make_beam(ICE, 0.12)
				player.get_parent().add_child(_beam)
			Sfx.play(&"lift", -6.0, 1.8)
		if _beam:
			_beam.visible = want
	if not beaming:
		return
	add_strain(12.0 * delta)
	var origin := hand_pos()
	var dir := player.aim_dir_from(origin)
	var reach := 28.0 * (0.9 + 0.1 * _mult())
	var end := origin + dir * reach
	var q := PhysicsRayQueryParameters3D.create(origin, end, 1 | 8)
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		end = hit["position"]
	Fx.place_beam(_beam, origin, end)
	(_beam.material_override as StandardMaterial3D).albedo_color.a = 0.7 + 0.3 * sin(Time.get_ticks_msec() * 0.03)
	_mist -= delta
	if _mist <= 0.0:
		_mist = 0.08
		Fx.burst(end, ICE, 3, 2.0, 0.12, 0.4, Vector3.UP, 90.0, -2.0)
	_beam_tick -= delta
	if _beam_tick > 0.0:
		return
	_beam_tick = 0.1
	var hits := 0
	for e in alive_enemies():
		var closest := Geometry3D.get_closest_point_to_segment(e.tk_center(), origin, end)
		if closest.distance_to(e.tk_center()) > 1.1:
			continue
		if not e.is_frozen():
			e.apply_chill(0.13 * (0.9 + 0.1 * _mult()))
			e.drain(1.0 * _mult())
		hits += 1
	if hits > 0:
		Progress.notify_combat()
		if randf() < 0.25:
			Progress.add_xp(1)


func _tick(delta: float) -> void:
	_deep_cd -= delta
	if _deep_cd <= 0.0:
		var frozen := 0
		for e in alive_enemies():
			if e.is_frozen():
				frozen += 1
		if frozen >= 3:
			_deep_cd = 6.0
			Progress.register_combo("DEEP FREEZE", 10 * frozen)
	for i in range(_walls.size() - 1, -1, -1):
		if not is_instance_valid(_walls[i]):
			_walls.remove_at(i)


# --- R: glacial spikes -------------------------------------------------------------

func _lift() -> void:
	var mult := _mult()
	var fwd := player.cam.forward()
	fwd.y = 0.0
	fwd = fwd.normalized()
	var start := player.global_position + fwd * 1.5
	var count := 8 + int(Progress.level / 3)
	var tally: Array[int] = [0]
	for i in count:
		var pos := start + fwd * i * 1.8
		get_tree().create_timer(i * 0.05).timeout.connect(_spike.bind(pos, fwd, 18.0 * mult, tally, i == count - 1))
	add_strain(22.0)
	cooldowns[&"lift"] = cooldown_max[&"lift"]
	_aim_timer = 0.8
	player.rig.play(&"slam", 0.5)
	Fx.shake(0.25)
	Sfx.play(&"boom", -4.0, 1.5)


func _ground_y(pos: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 4.0, pos + Vector3.DOWN * 10.0, 1)
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return pos.y
	var hp: Vector3 = hit["position"]
	return hp.y


func _spike(pos: Vector3, fwd: Vector3, dmg: float, tally: Array[int], last: bool) -> void:
	if not is_inside_tree():
		return
	pos.y = _ground_y(pos)
	var mi := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.65
	cone.height = 3.0
	cone.radial_segments = 6
	mi.mesh = cone
	mi.material_override = _ice_mat
	player.get_parent().add_child(mi)
	mi.global_position = pos + Vector3.DOWN * 1.6
	mi.rotation = Vector3(randf_range(-0.25, 0.25) + fwd.z * 0.2, randf() * TAU, randf_range(-0.25, 0.25) - fwd.x * 0.2)
	var tw := mi.create_tween()
	tw.tween_property(mi, "global_position:y", pos.y + 1.2, 0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.2)
	tw.tween_property(mi, "global_position:y", pos.y - 1.8, 0.4)
	tw.tween_callback(mi.queue_free)
	Fx.burst(pos + Vector3.UP * 0.3, ICE, 8, 6.0, 0.12, 0.45, Vector3.UP, 40.0, -14.0)
	Sfx.play(&"hit", -8.0, 1.6)
	for n in _targets():
		var center: Vector3 = n.call(&"tk_center")
		if Vector2(center.x - pos.x, center.z - pos.z).length() > 1.7 or absf(center.y - pos.y) > 3.0:
			continue
		if n.call(&"tk_push", Vector3.UP * 14.0 + fwd * 3.0, dmg, &"ice"):
			tally[0] += 1
		var e := n as Enemy
		if e and not e.dead:
			e.apply_chill(0.45)
	if last:
		if tally[0] >= 2:
			Progress.register_combo("SPIKE JUGGLE", 10 * tally[0])
		Progress.add_xp(3 + tally[0] * 3)


# --- Q: frost slam -----------------------------------------------------------------

func _on_slam_target(n: Node3D, _falloff: float, h: float) -> void:
	var e := n as Enemy
	if e and not e.dead:
		e.freeze(2.2 + h * 0.05)


func _on_slam_landed(pos: Vector3, radius: float, _h: float) -> void:
	Fx.burst(pos, ICE, 40, 10.0, 0.18, 0.9, Vector3.UP, 80.0, -10.0)
	Fx.ring(pos + Vector3.UP * 0.05, radius, Color(0.9, 1.0, 1.0), 1.0, Vector3.UP, 0.3)
	Sfx.play(&"catch", 0.0, 0.4)


func _slam_combo_name() -> String:
	return "GLACIAL METEOR"


# --- E: ice wall --------------------------------------------------------------------

func _handle_shield(_delta: float) -> void:
	if not Input.is_action_just_pressed(&"shield"):
		return
	if not Progress.is_unlocked(&"shield"):
		_locked_msg(&"shield")
		return
	if not can_use(&"shield"):
		return
	cooldowns[&"shield"] = cooldown_max[&"shield"]
	add_strain(18.0)
	var fwd := player.cam.forward()
	fwd.y = 0.0
	fwd = fwd.normalized()
	var target := player.aim_point(16.0)
	var flat := Vector3(target.x - player.global_position.x, 0, target.z - player.global_position.z)
	var dist := clampf(flat.length(), 4.0, 14.0)
	var pos := player.global_position + fwd * dist
	pos.y = _ground_y(pos)
	_raise_wall(pos, fwd)


func _raise_wall(pos: Vector3, facing: Vector3) -> void:
	if _walls.size() >= MAX_WALLS and is_instance_valid(_walls[0]):
		_shatter_wall(_walls[0])
	var size := Vector3(7.0, 3.6, 0.9)
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = Vector3(0, size.y * 0.5, 0)
	wall.add_child(cs)
	for i in 5:
		var chunk := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(size.x / 5.0 + 0.1, size.y * randf_range(0.85, 1.15), size.z * randf_range(0.9, 1.3))
		chunk.mesh = bm
		chunk.material_override = _ice_mat
		chunk.position = Vector3(-size.x * 0.5 + size.x / 10.0 + i * size.x / 5.0, bm.size.y * 0.5, randf_range(-0.1, 0.1))
		chunk.rotation = Vector3(randf_range(-0.08, 0.08), 0, randf_range(-0.08, 0.08))
		wall.add_child(chunk)
	player.get_parent().add_child(wall)
	wall.global_position = pos + Vector3.DOWN * size.y
	wall.global_basis = Basis.looking_at(facing, Vector3.UP)
	_walls.append(wall)
	var tw := wall.create_tween()
	tw.tween_property(wall, "global_position:y", pos.y, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(8.0)
	tw.tween_callback(_shatter_wall.bind(wall))

	var right := facing.cross(Vector3.UP).normalized()
	var launched := 0
	for n in _targets():
		var center: Vector3 = n.call(&"tk_center")
		var rel := center - pos
		if absf(rel.dot(right)) > size.x * 0.5 + 0.4 or absf(rel.dot(facing)) > 1.4 or absf(rel.y) > 3.0:
			continue
		if n.call(&"tk_push", Vector3.UP * 16.0 + facing * 4.0, 15.0 * _mult(), &"ice"):
			launched += 1
		var e := n as Enemy
		if e and not e.dead:
			e.apply_chill(0.5)
	Fx.burst(pos + Vector3.UP * 0.5, ICE, 30, 9.0, 0.18, 0.6, Vector3.UP, 50.0, -14.0)
	Fx.dust(pos, 16, 6.0)
	Fx.shake(0.25)
	Sfx.play(&"boom", -4.0, 1.4)
	Sfx.play(&"catch", -2.0, 0.7)
	if launched > 0:
		Progress.register_combo("ICE ERUPTION", 12 * launched)
	Progress.add_xp(2 + launched * 3)


func _shatter_wall(wall: StaticBody3D) -> void:
	if not is_instance_valid(wall):
		return
	_walls.erase(wall)
	Fx.burst(wall.global_position + Vector3.UP * 1.8, ICE, 30, 7.0, 0.25, 0.8, Vector3.UP, 120.0, -16.0)
	Sfx.play(&"catch", -6.0, 0.6)
	wall.queue_free()
