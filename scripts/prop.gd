class_name Prop
extends RigidBody3D
## Throwable physics object. Implements the same tk_* interface as Enemy.

enum Type { CRATE, BARREL, EXPLOSIVE, CAR }

var type: Type = Type.CRATE
var _held := false
var _hold_target := Vector3.ZERO
var _lift_time := 0.0
var _lift_y := 0.0
var _danger_time := 0.0
var _hit_cd := 0.0
var _exploded := false
var _mats: Array[StandardMaterial3D] = []
var _hold_dist := 3.6
var _min_level := 1
var _impact_scale := 1.5


func _ready() -> void:
	add_to_group(&"props")
	add_to_group(&"tk_target")
	collision_layer = 8
	collision_mask = 1 | 2 | 4 | 8 | 16
	contact_monitor = true
	max_contacts_reported = 4
	continuous_cd = true
	body_entered.connect(_on_body_entered)
	match type:
		Type.CRATE:
			mass = 40.0
			_add_box(Vector3(1.1, 1.1, 1.1), Color(0.55, 0.38, 0.2), Vector3(0, 0.55, 0))
			_add_shape_box(Vector3(1.1, 1.1, 1.1), Vector3(0, 0.55, 0))
		Type.BARREL:
			mass = 55.0
			_add_cyl(0.42, 1.15, Color(0.25, 0.35, 0.45), Vector3(0, 0.575, 0))
			_add_shape_cyl(0.42, 1.15, Vector3(0, 0.575, 0))
			_impact_scale = 1.7
		Type.EXPLOSIVE:
			mass = 50.0
			_add_cyl(0.42, 1.15, Color(0.75, 0.1, 0.08), Vector3(0, 0.575, 0))
			_add_cyl(0.43, 0.15, Color(1.0, 0.85, 0.1), Vector3(0, 0.7, 0), 2.0)
			_add_shape_cyl(0.42, 1.15, Vector3(0, 0.575, 0))
		Type.CAR:
			mass = 900.0
			_hold_dist = 6.5
			_min_level = 3
			_impact_scale = 4.5
			var palette: Array[Color] = [Color(0.7, 0.1, 0.1), Color(0.1, 0.3, 0.7), Color(0.85, 0.85, 0.85), Color(0.15, 0.15, 0.15), Color(0.9, 0.7, 0.1)]
			var c := palette[randi() % palette.size()]
			_add_box(Vector3(4.2, 0.8, 1.9), c, Vector3(0, 0.75, 0))
			_add_box(Vector3(2.3, 0.65, 1.75), c.darkened(0.15), Vector3(-0.2, 1.45, 0))
			_add_box(Vector3(2.35, 0.45, 1.6), Color(0.1, 0.12, 0.16), Vector3(-0.2, 1.45, 0)).scale = Vector3(1, 1, 1.12)
			for wx: float in [-1.35, 1.35]:
				for wz: float in [-0.9, 0.9]:
					var w := _add_cyl(0.38, 0.3, Color(0.05, 0.05, 0.05), Vector3(wx, 0.38, wz))
					w.rotation = Vector3(deg_to_rad(90.0), 0, 0)
			_add_box(Vector3(0.05, 0.2, 0.4), Color(1, 1, 0.8), Vector3(-2.11, 0.85, 0.6), 3.0)
			_add_box(Vector3(0.05, 0.2, 0.4), Color(1, 1, 0.8), Vector3(-2.11, 0.85, -0.6), 3.0)
			_add_box(Vector3(0.05, 0.2, 0.4), Color(1, 0.1, 0.1), Vector3(2.11, 0.85, 0.6), 2.0)
			_add_box(Vector3(0.05, 0.2, 0.4), Color(1, 0.1, 0.1), Vector3(2.11, 0.85, -0.6), 2.0)
			_add_shape_box(Vector3(4.2, 1.5, 1.9), Vector3(0, 0.95, 0))
	linear_damp = 0.05
	angular_damp = 0.5


func _mat(c: Color, emit: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.5
	m.emission_enabled = true
	if emit > 0.0:
		m.emission = c
		m.emission_energy_multiplier = emit
	else:
		m.emission = Color.BLACK
		_mats.append(m)
	return m


func _add_box(size: Vector3, c: Color, pos: Vector3, emit: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = _mat(c, emit)
	mi.position = pos
	add_child(mi)
	return mi


func _add_cyl(r: float, h: float, c: Color, pos: Vector3, emit: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cy := CylinderMesh.new()
	cy.top_radius = r
	cy.bottom_radius = r
	cy.height = h
	cy.radial_segments = 16
	cy.rings = 1
	mi.mesh = cy
	mi.material_override = _mat(c, emit)
	mi.position = pos
	add_child(mi)
	return mi


func _add_shape_box(size: Vector3, pos: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = pos
	add_child(cs)


func _add_shape_cyl(r: float, h: float, pos: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var c := CylinderShape3D.new()
	c.radius = r
	c.height = h
	cs.shape = c
	cs.position = pos
	add_child(cs)


func _set_glow(on: bool) -> void:
	for m in _mats:
		m.emission = Progress.theme_color() if on else Color.BLACK
		m.emission_energy_multiplier = 0.22 if on else 0.0


# --- tk interface -----------------------------------------------------------------

func tk_center() -> Vector3:
	return global_position + global_basis.y * (0.95 if type == Type.CAR else 0.55)


func tk_airborne() -> bool:
	return _held or _lift_time > 0.0


func tk_can_grab() -> bool:
	return Progress.level >= _min_level


func tk_hold_distance() -> float:
	return _hold_dist


func tk_grab() -> void:
	_hold_target = tk_center()
	_held = true
	_lift_time = 0.0
	gravity_scale = 0.0
	sleeping = false
	_set_glow(true)


func tk_hold(pos: Vector3) -> void:
	_hold_target = pos


func tk_throw(vel: Vector3) -> void:
	_held = false
	gravity_scale = 1.0
	var heavy := 0.75 if type == Type.CAR else 1.0
	linear_velocity = vel * heavy
	angular_velocity = Vector3(randf_range(-4, 4), randf_range(-4, 4), randf_range(-4, 4)) * heavy
	_danger_time = 2.5
	_set_glow(false)


func tk_push(vel: Vector3, _dmg: float, source: StringName) -> bool:
	if _held:
		return false
	sleeping = false
	var heavy := 0.6 if type == Type.CAR else 1.0
	if type == Type.CAR and Progress.level < _min_level:
		heavy = 0.25
	linear_velocity += vel * heavy
	angular_velocity += Vector3(randf_range(-5, 5), randf_range(-3, 3), randf_range(-5, 5)) * heavy
	_danger_time = 2.0
	if type == Type.EXPLOSIVE and (source in [&"bullet", &"slam", &"fire", &"lightning", &"explosion"] or vel.length() > 22.0):
		_explode.call_deferred()
	return false


func tk_lift(height: float, duration: float) -> bool:
	if _held:
		return false
	if type == Type.CAR and Progress.level < _min_level:
		return false
	_lift_time = duration
	_lift_y = global_position.y + height
	gravity_scale = 0.0
	sleeping = false
	_set_glow(true)
	return false


func _physics_process(delta: float) -> void:
	_hit_cd -= delta
	_danger_time -= delta
	if _held:
		var to := _hold_target - tk_center()
		var gain := 6.0 if type == Type.CAR else 11.0
		linear_velocity = to * gain
		angular_velocity = angular_velocity.lerp(Vector3(0.4, 0.9, 0.2), 1.0 - exp(-3.0 * delta))
	elif _lift_time > 0.0:
		_lift_time -= delta
		var v := linear_velocity
		v.x *= exp(-3.0 * delta)
		v.z *= exp(-3.0 * delta)
		v.y = (_lift_y - global_position.y) * 3.0
		linear_velocity = v
		angular_velocity = angular_velocity.lerp(Vector3(0.5, 1.2, 0.3), 1.0 - exp(-2.0 * delta))
		if _lift_time <= 0.0:
			gravity_scale = 1.0
			_set_glow(false)
	if global_position.y < -30.0:
		queue_free()


func _on_body_entered(body: Node) -> void:
	var speed := linear_velocity.length()
	if type == Type.EXPLOSIVE and _danger_time > 0.0 and speed > 9.0:
		_explode.call_deferred()
		return
	if _hit_cd > 0.0 or speed < 7.0:
		return
	var e := body as Enemy
	if e == null:
		if speed > 10.0 and (type == Type.CAR or type == Type.CRATE):
			Fx.dust(global_position, 6, 4.0)
			Sfx.play(&"hit", -6.0, 0.5)
		return
	_hit_cd = 0.15
	var was_alive := not e.dead
	e.tk_push(linear_velocity * 0.6 + Vector3.UP * 5.0, speed * _impact_scale * Progress.power_mult(), &"prop")
	Fx.shake(0.15 if type != Type.CAR else 0.4)
	if was_alive and _danger_time > 0.0:
		if type == Type.CAR:
			Progress.register_combo("CAR CRASH", 35)
		else:
			Progress.register_combo("SPECIAL DELIVERY", 12)


func _explode() -> void:
	if _exploded:
		return
	_exploded = true
	var pos := global_position + Vector3.UP * 0.5
	var radius := 7.0
	var hits := 0
	for n in get_tree().get_nodes_in_group(&"tk_target"):
		if n == self:
			continue
		var n3 := n as Node3D
		var c: Vector3 = n3.call(&"tk_center")
		var to := c - pos
		var d := to.length()
		if d > radius:
			continue
		var fall := 1.0 - d / radius
		var launch := to.normalized() * 22.0 * fall + Vector3.UP * 12.0 * fall
		var counted: bool = n3.call(&"tk_push", launch, 70.0 * fall * Progress.power_mult(), &"explosion")
		if counted:
			hits += 1
	var pl := get_tree().get_first_node_in_group(&"player") as Player
	if pl and pl.chest().distance_to(pos) < radius * 0.7:
		pl.take_hit(15.0, (pl.chest() - pos).normalized() * 12.0)
	Fx.sphere_flash(pos, radius * 0.8, Color(1.0, 0.55, 0.15), 0.45)
	Fx.ring(pos, radius * 1.3, Color(1.0, 0.7, 0.3), 0.5)
	Fx.burst(pos, Color(1.0, 0.6, 0.1), 40, 16.0, 0.2, 0.8)
	Fx.burst(pos, Color(0.15, 0.15, 0.15), 30, 8.0, 0.5, 1.6, Vector3.UP, 60.0, 2.0)
	Fx.shake(0.7)
	Fx.hit_stop(0.08)
	Sfx.play(&"explode", 3.0)
	if hits > 0:
		Progress.register_combo("KABOOM", 15 + 10 * hits)
	queue_free()
