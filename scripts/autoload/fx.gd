extends Node
## Visual feedback: shockwaves, particle bursts, damage numbers, shake and hit-stop.

var camera_rig: CameraRig = null
var _hit_stop_id: int = 0


func world() -> Node:
	return get_tree().current_scene


func shake(amount: float) -> void:
	if is_instance_valid(camera_rig):
		camera_rig.add_trauma(amount)


func fov_kick(amount: float) -> void:
	if is_instance_valid(camera_rig):
		camera_rig.kick_fov(amount)


func hit_stop(duration: float = 0.07, slow: float = 0.05) -> void:
	_hit_stop_id += 1
	var my_id := _hit_stop_id
	Engine.time_scale = slow
	await get_tree().create_timer(duration, true, false, true).timeout
	if my_id == _hit_stop_id:
		Engine.time_scale = 1.0


func additive(color: Color, energy: float = 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(color.r * energy, color.g * energy, color.b * energy, color.a)
	return m


func orient_up(n: Node3D, up: Vector3) -> void:
	var y := up.normalized()
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.UP)) > 0.95 else Vector3.UP
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	n.global_basis = Basis(x, y, z)


func ring(pos: Vector3, radius: float, color: Color, duration: float = 0.45,
		normal: Vector3 = Vector3.UP, thickness: float = 0.1) -> void:
	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.0 - thickness
	torus.outer_radius = 1.0
	torus.rings = 48
	torus.ring_segments = 6
	mi.mesh = torus
	var mat := additive(color)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world().add_child(mi)
	mi.global_position = pos
	orient_up(mi, normal)
	mi.scale = Vector3(0.2, 0.2, 0.2)
	var tw := mi.create_tween().set_parallel()
	tw.tween_property(mi, "scale", Vector3(radius, radius * 0.5, radius), duration) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, duration).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)


func sphere_flash(pos: Vector3, radius: float, color: Color, duration: float = 0.35) -> void:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 1.0
	s.height = 2.0
	s.radial_segments = 24
	s.rings = 12
	mi.mesh = s
	var mat := additive(color, 1.0)
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world().add_child(mi)
	mi.global_position = pos
	mi.scale = Vector3.ONE * radius * 0.2
	var tw := mi.create_tween().set_parallel()
	tw.tween_property(mi, "scale", Vector3.ONE * radius, duration) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, duration)
	tw.chain().tween_callback(mi.queue_free)


## Telekinetic push: rings that race forward along `dir` and widen with distance.
func cone_wave(origin: Vector3, dir: Vector3, length: float, charge: float) -> void:
	var col := Color(0.55, 0.85, 1.0, 0.9)
	var count := 4 + int(charge * 4.0)
	for i in count:
		var k := float(i + 1) / count
		var delay := k * 0.12
		var pos := origin + dir * length * k * 0.8
		var r := 0.6 + length * k * (0.25 + 0.35 * charge)
		get_tree().create_timer(delay).timeout.connect(ring.bind(pos, r, col, 0.35, dir, 0.08))
	sphere_flash(origin + dir * 0.8, 0.9 + charge, col, 0.2)
	burst(origin + dir * 1.2, col, 10 + int(charge * 20.0), 14.0 + charge * 10.0, 0.08, 0.4, dir, 25.0, 0.0)


func burst(pos: Vector3, color: Color, amount: int = 14, speed: float = 8.0, size: float = 0.14,
		lifetime: float = 0.6, dir: Vector3 = Vector3.UP, spread: float = 180.0,
		gravity: float = -14.0) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = maxi(amount, 1)
	p.lifetime = lifetime
	var m := BoxMesh.new()
	m.size = Vector3.ONE * size
	p.mesh = m
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	p.material_override = mat
	p.direction = dir.normalized() if dir.length() > 0.01 else Vector3.UP
	p.spread = spread
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0.0, gravity, 0.0)
	p.angular_velocity_min = -360.0
	p.angular_velocity_max = 360.0
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	p.scale_amount_curve = curve
	world().add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.emitting = true


func dust(pos: Vector3, amount: int = 18, radius_speed: float = 7.0) -> void:
	burst(pos + Vector3.UP * 0.2, Color(0.55, 0.5, 0.45), amount, radius_speed, 0.35, 0.9,
		Vector3.UP, 80.0, -6.0)


func damage_number(pos: Vector3, amount: float, color: Color = Color.WHITE, big: bool = false) -> void:
	var l := Label3D.new()
	l.text = str(int(round(amount)))
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = 96 if big else 64
	l.outline_size = 18
	l.modulate = color
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.pixel_size = 0.006
	world().add_child(l)
	l.global_position = pos + Vector3(randf_range(-0.4, 0.4), 0.3, randf_range(-0.4, 0.4))
	l.scale = Vector3.ONE * 0.3
	var tw := l.create_tween().set_parallel()
	tw.tween_property(l, "scale", Vector3.ONE * (1.4 if big else 1.0), 0.18) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "global_position", l.global_position + Vector3.UP * 1.6, 0.9) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(l, "modulate:a", 0.0, 0.35).set_delay(0.55)
	tw.tween_property(l, "outline_modulate:a", 0.0, 0.35).set_delay(0.55)
	tw.chain().tween_callback(l.queue_free)
