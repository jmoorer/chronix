class_name PyroPowers
extends Powers
## Pyrokinesis: fireballs, flamethrower, ring of fire, molten slam, bullet-melting heat shield.

const FIRE := Color(1.0, 0.45, 0.12)

var _flame: CPUParticles3D
var _flame_tick := 0.0
var _crackle := 0.0
var _zones: Array[Dictionary] = []
var _melted := 0
var _shield_time := 0.0
var _aura_tick := 0.0
var _inferno_cd := 0.0


func _init() -> void:
	color = FIRE
	cooldown_max = {&"push": 0.38, &"grab": 0.0, &"fly": 0.3, &"lift": 5.0, &"slam": 2.5, &"shield": 0.8}


func _ready() -> void:
	super()
	_build_flame.call_deferred()


func _build_flame() -> void:
	_flame = CPUParticles3D.new()
	_flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flame.amount = 140
	_flame.lifetime = 0.55
	_flame.local_coords = false
	var m := Fx.low_sphere(0.16, 8)
	_flame.mesh = m
	var mat := Fx.additive(Color.WHITE, 1.0)
	mat.vertex_color_use_as_albedo = true
	_flame.material_override = mat
	_flame.direction = Vector3(0, 0, -1)
	_flame.spread = 11.0
	_flame.initial_velocity_min = 15.0
	_flame.initial_velocity_max = 21.0
	_flame.gravity = Vector3(0, 3.0, 0)
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.3))
	curve.add_point(Vector2(0.5, 1.6))
	curve.add_point(Vector2(1, 0.4))
	_flame.scale_amount_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, Color(1.3, 1.0, 0.45))
	grad.set_color(1, Color(0.25, 0.03, 0.0, 0.0))
	grad.add_point(0.3, Color(1.1, 0.38, 0.05))
	grad.add_point(0.7, Color(0.6, 0.1, 0.02, 0.6))
	_flame.color_ramp = grad
	_flame.emitting = false
	player.get_parent().add_child(_flame)


func _exit_tree() -> void:
	if is_instance_valid(_flame):
		_flame.queue_free()


# --- LMB: fireball -------------------------------------------------------------

func _fire_push(c: float) -> void:
	var mult := _mult()
	add_strain(8.0 + 14.0 * c)
	cooldowns[&"push"] = cooldown_max[&"push"]
	_aim_timer = 1.2
	var origin := hand_pos()
	var dir := player.aim_dir_from(origin)
	var dmg := (16.0 + 34.0 * c) * mult
	var radius := (2.8 + 3.4 * c) * (0.9 + 0.1 * mult)
	var p := Projectile.new()
	p.kind = Projectile.Kind.FIRE
	p.velocity = dir * (42.0 + 10.0 * c)
	p.damage = dmg
	p.from_enemy = false
	p.size = 1.0 + 1.6 * c
	p.on_hit_enemy = func(_e: Enemy, _pos: Vector3) -> void: pass
	p.on_impact = _fireball_explode.bind(radius, dmg, c)
	player.get_parent().add_child(p)
	p.global_position = origin + dir * 0.4
	player.rig.play(&"push", 0.5)
	Fx.burst(origin, FIRE, 10 + int(c * 20.0), 6.0, 0.12, 0.3, dir, 30.0, 2.0)
	Fx.fov_kick(3.0 + 5.0 * c)
	Fx.shake(0.1 + 0.2 * c)
	Sfx.play(&"whoosh", -2.0, 0.7 - 0.2 * c)
	Progress.add_xp(1)


func _fireball_explode(pos: Vector3, radius: float, dmg: float, c: float) -> void:
	var hits := 0
	for n in _targets():
		var center: Vector3 = n.call(&"tk_center")
		var to := center - pos
		var d := to.length()
		if d > radius:
			continue
		var fall := 1.0 - d / radius * 0.5
		var launch := to.normalized() * (7.0 + 10.0 * c) * fall + Vector3.UP * (5.0 + 5.0 * c) * fall
		var e := n as Enemy
		var amount := dmg * fall
		if e and not e.dead and e.is_burning():
			amount *= 1.6
			Progress.register_combo("COMBUSTION", 15)
			Fx.sphere_flash(e.tk_center(), 1.6, Color(1.0, 0.8, 0.3), 0.25)
		if n.call(&"tk_push", launch, amount, &"fire"):
			hits += 1
		if e and not e.dead:
			e.apply_burn(3.0 + 2.0 * c, 9.0 * _mult())
	Fx.sphere_flash(pos, radius * 0.4, FIRE, 0.25)
	Fx.ring(pos + Vector3.UP * 0.1, radius * 1.2, Color(1.0, 0.7, 0.3), 0.4)
	Fx.burst(pos, FIRE, 20 + int(c * 25.0), 9.0 + 6.0 * c, 0.16, 0.6)
	Fx.burst(pos, Color(0.15, 0.12, 0.1), 10, 3.0, 0.4, 1.2, Vector3.UP, 50.0, 3.0)
	Fx.shake(0.2 + 0.35 * c)
	Sfx.play(&"boom", -3.0 + 4.0 * c, 1.3 - 0.4 * c)
	if hits > 0 and c > 0.6:
		Fx.hit_stop(0.06)
	if hits >= 3:
		Progress.register_combo("FIRESTORM", 10 * hits)
	Progress.add_xp(hits * 4)
	if hits > 0:
		Progress.notify_combat()


# --- RMB: flamethrower ---------------------------------------------------------

func _handle_grab() -> void:
	pass


func _update_hold(delta: float) -> void:
	if _flame == null:
		return
	var want := Input.is_action_pressed(&"grab") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
		and can_use(&"grab") and not charging
	if want != beaming:
		beaming = want
		_flame.emitting = want
		player.rig.aiming = want
		if want:
			Sfx.play(&"whoosh", -3.0, 0.5)
	if not beaming:
		return
	add_strain(13.0 * delta)
	var origin := hand_pos()
	var dir := player.aim_dir_from(origin)
	_flame.global_position = origin
	var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	_flame.global_basis = Basis.looking_at(dir, up)
	_crackle -= delta
	if _crackle <= 0.0:
		_crackle = 0.22
		Sfx.play(&"whoosh", -10.0, randf_range(0.4, 0.6))
	_flame_tick -= delta
	if _flame_tick > 0.0:
		return
	_flame_tick = 0.1
	var reach := 9.5 * (0.9 + 0.1 * _mult())
	var hits := 0
	for n in _targets():
		var center: Vector3 = n.call(&"tk_center")
		var to := center - origin
		var d := to.length()
		if d > reach or to.normalized().dot(dir) < cos(deg_to_rad(18.0)):
			continue
		var e := n as Enemy
		if e:
			if e.dead:
				continue
			e.apply_burn(2.5, 14.0 * _mult())
			e.drain(2.0 * _mult())
			if not e.boss:
				e.velocity += dir * 0.8
			hits += 1
		else:
			n.call(&"tk_push", dir * 0.5, 0.0, &"fire")
	if hits > 0:
		Progress.notify_combat()
		if randf() < 0.3:
			Progress.add_xp(1)


func _tick(delta: float) -> void:
	_inferno_cd -= delta
	if _inferno_cd <= 0.0:
		var burning := 0
		for e in alive_enemies():
			if e.is_burning():
				burning += 1
		if burning >= 3:
			_inferno_cd = 6.0
			Progress.register_combo("INFERNO", 10 * burning)
	for i in range(_zones.size() - 1, -1, -1):
		var z := _zones[i]
		var t: float = z["time"]
		t -= delta
		z["time"] = t
		var tick: float = z["tick"]
		tick -= delta
		if tick <= 0.0:
			tick = 0.4
			var zp: Vector3 = z["pos"]
			var zr: float = z["radius"]
			for e in enemies_in_radius(zp, zr):
				e.apply_burn(2.0, 10.0 * _mult())
		z["tick"] = tick
		if t <= 0.0:
			var fx: Node = z["fx"]
			if is_instance_valid(fx):
				fx.queue_free()
			_zones.remove_at(i)
	if shield_active:
		_shield_time += delta
		_aura_tick -= delta
		if _aura_tick <= 0.0:
			_aura_tick = 0.3
			for e in enemies_in_radius(player.chest(), 3.0):
				e.apply_burn(2.0, 10.0 * _mult())


func _fire_zone(pos: Vector3, radius: float, duration: float, ring: bool) -> void:
	var p := CPUParticles3D.new()
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.amount = int(radius * (14.0 if ring else 9.0))
	p.lifetime = 0.7
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = radius
	p.emission_ring_inner_radius = radius - 0.8 if ring else 0.0
	p.emission_ring_height = 0.1
	var m := Fx.low_sphere(0.18, 8)
	p.mesh = m
	var mat := Fx.additive(Color.WHITE, 1.0)
	mat.vertex_color_use_as_albedo = true
	p.material_override = mat
	p.direction = Vector3.UP
	p.spread = 10.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 4.0
	p.gravity = Vector3(0, 2.0, 0)
	var grad := Gradient.new()
	grad.set_color(0, Color(1.2, 0.55, 0.08))
	grad.set_color(1, Color(0.4, 0.04, 0.0, 0.0))
	p.color_ramp = grad
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0.1))
	p.scale_amount_curve = curve
	player.get_parent().add_child(p)
	p.global_position = pos + Vector3.UP * 0.1
	p.emitting = true
	_zones.append({"pos": pos, "radius": radius, "time": duration, "tick": 0.0, "fx": p})


# --- R: ring of fire -----------------------------------------------------------

func _lift() -> void:
	var mult := _mult()
	var radius := 9.0 * (0.85 + 0.15 * mult)
	var origin := player.global_position
	var hits := 0
	for n in _targets():
		var center: Vector3 = n.call(&"tk_center")
		var flat := Vector3(center.x - origin.x, 0, center.z - origin.z)
		if flat.length() > radius or absf(center.y - origin.y) > 6.0:
			continue
		var launch := flat.normalized() * 15.0 + Vector3.UP * 7.0
		if n.call(&"tk_push", launch, 20.0 * mult, &"fire"):
			hits += 1
		var e := n as Enemy
		if e and not e.dead:
			e.apply_burn(4.0, 10.0 * mult)
	add_strain(24.0)
	cooldowns[&"lift"] = cooldown_max[&"lift"]
	_aim_timer = 0.6
	player.rig.play(&"lift", 0.8)
	var ground := origin + Vector3.UP * 0.15
	Fx.ring(ground, radius, FIRE, 0.5, Vector3.UP, 0.18)
	Fx.ring(ground + Vector3.UP * 0.6, radius * 0.8, Color(1.0, 0.8, 0.4), 0.6)
	Fx.burst(ground, FIRE, 60, 14.0, 0.2, 0.7, Vector3.UP, 85.0, 2.0)
	Fx.shake(0.4)
	Fx.fov_kick(8.0)
	Sfx.play(&"boom", 0.0, 0.9)
	Sfx.play(&"whoosh", -2.0, 0.5)
	_fire_zone(origin, radius * 0.9, 4.0, true)
	if hits >= 2:
		Progress.register_combo("RING OF FIRE", 8 * hits)
	Progress.add_xp(4 + hits * 3)


# --- Q: molten slam ------------------------------------------------------------

func _on_slam_target(n: Node3D, _falloff: float, _h: float) -> void:
	var e := n as Enemy
	if e and not e.dead:
		e.apply_burn(4.0, 12.0 * _mult())


func _on_slam_landed(pos: Vector3, radius: float, h: float) -> void:
	Fx.burst(pos, FIRE, 40, 12.0, 0.2, 0.8, Vector3.UP, 70.0, -8.0)
	_fire_zone(pos, radius * 0.55, 4.0 + h * 0.08, false)


func _slam_combo_name() -> String:
	return "MOLTEN METEOR"


# --- E: heat shield ------------------------------------------------------------

func catch_projectile(p: Projectile) -> void:
	_melted += 1
	Fx.burst(p.global_position, FIRE, 6, 3.0, 0.08, 0.3, Vector3.UP, 60.0, 4.0)
	Sfx.play(&"catch", -8.0, 0.6)
	p.queue_free()
	Progress.add_xp(1)


func _end_shield(fire: bool) -> void:
	super(fire)
	if fire and _shield_time > 0.25:
		var n := mini(_melted, 15)
		var radius := 4.5 + 0.45 * n
		var dmg := (10.0 + 6.0 * n) * _mult()
		var origin := player.chest()
		var hits := 0
		for t in _targets():
			var center: Vector3 = t.call(&"tk_center")
			var to := center - origin
			if to.length() > radius:
				continue
			if t.call(&"tk_push", to.normalized() * (10.0 + n) + Vector3.UP * 5.0, dmg, &"fire"):
				hits += 1
			var e := t as Enemy
			if e and not e.dead:
				e.apply_burn(3.0, 10.0 * _mult())
		Fx.sphere_flash(origin, radius * 0.8, FIRE, 0.35)
		Fx.ring(origin, radius, Color(1.0, 0.8, 0.4), 0.4)
		Fx.burst(origin, FIRE, 30 + n * 3, 12.0, 0.15, 0.6)
		Fx.shake(0.25 + n * 0.02)
		Sfx.play(&"boom", -2.0, 1.2)
		if _melted >= 3:
			Progress.register_combo("MELTDOWN", 6 * _melted)
		Progress.add_xp(2 + hits * 3)
	_melted = 0
	_shield_time = 0.0
