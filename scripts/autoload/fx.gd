extends Node
## Visual feedback: shockwaves, particle bursts, damage numbers, shake and hit-stop.

var camera_rig: CameraRig = null
var _hit_stop_id: int = 0
var _spheres: Dictionary[Vector2, SphereMesh] = {}
var _boxes: Dictionary[float, BoxMesh] = {}
var _flat_mats: Dictionary[Color, StandardMaterial3D] = {}
var _fade_curve: Curve


## Shared low-poly sphere. SphereMesh defaults to 64x32 segments (~4k tris), which is ruinous
## as a particle mesh. Callers must not modify the returned mesh.
func low_sphere(radius: float, segments: int = 8) -> SphereMesh:
	var key := Vector2(snappedf(radius, 0.001), segments)
	var s: SphereMesh = _spheres.get(key)
	if s == null:
		s = SphereMesh.new()
		s.radius = radius
		s.height = radius * 2.0
		s.radial_segments = segments
		s.rings = maxi(segments / 2, 3)
		_spheres[key] = s
	return s


func _shared_box(size: float) -> BoxMesh:
	var key := snappedf(size, 0.001)
	var b: BoxMesh = _boxes.get(key)
	if b == null:
		b = BoxMesh.new()
		b.size = Vector3.ONE * size
		_boxes[key] = b
	return b


func _flat_mat(color: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = _flat_mats.get(color)
	if m == null:
		m = StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = color
		_flat_mats[color] = m
	return m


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
	mi.mesh = low_sphere(1.0, 20)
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
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = mini(maxi(amount, 1), 48)
	p.lifetime = lifetime
	p.mesh = _shared_box(size)
	if _flat_mats.size() > 256:
		_flat_mats.clear()
	p.material_override = _flat_mat(color)
	p.direction = dir.normalized() if dir.length() > 0.01 else Vector3.UP
	p.spread = spread
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0.0, gravity, 0.0)
	p.angular_velocity_min = -360.0
	p.angular_velocity_max = 360.0
	if _fade_curve == null:
		_fade_curve = Curve.new()
		_fade_curve.add_point(Vector2(0.0, 1.0))
		_fade_curve.add_point(Vector2(1.0, 0.0))
	p.scale_amount_curve = _fade_curve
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


## Jagged lightning bolt made of thin glowing segments; fades in ~0.15 s.
func lightning(from: Vector3, to: Vector3, color: Color, width: float = 0.07,
		jag: float = 0.6, life: float = 0.15) -> void:
	var root := Node3D.new()
	world().add_child(root)
	var mat := additive(color, 3.0)
	var segs := maxi(int(from.distance_to(to) / 1.2), 3)
	var prev := from
	var axis := (to - from).normalized()
	var side := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var up := side.cross(axis).normalized()
	for i in segs:
		var k := float(i + 1) / segs
		var p := from.lerp(to, k)
		if i < segs - 1:
			p += side * randf_range(-jag, jag) + up * randf_range(-jag, jag)
		_segment(root, prev, p, width, mat)
		if randf() < 0.25 and i < segs - 1:
			var fork := p + (side * randf_range(-1, 1) + up * randf_range(-1, 1) + axis * 0.5).normalized() * randf_range(0.8, 1.8)
			_segment(root, p, fork, width * 0.6, mat)
		prev = p
	var tw := root.create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, life)
	tw.tween_callback(root.queue_free)


func _segment(parent: Node3D, a: Vector3, b: Vector3, width: float, mat: Material) -> void:
	var len := a.distance_to(b)
	if len < 0.01:
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(width, width, len)
	mi.mesh = bm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	var mid := (a + b) * 0.5
	var dir := (b - a).normalized()
	var up_ref := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	mi.global_transform = Transform3D(Basis.looking_at(dir, up_ref), mid)


## Glowing ghost of a character's current pose that fades out in place (dodge after-image).
func afterimage(rig: CharacterRig, color: Color, life: float = 0.35, alpha: float = 0.5) -> void:
	var mi := rig.snapshot()
	if mi == null:
		return
	var mat := additive(Color(color.r, color.g, color.b, alpha), 1.3)
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mi.material_override = mat
	world().add_child(mi)
	mi.global_transform = rig.mesh_transform()
	var tw := mi.create_tween().set_parallel()
	tw.tween_property(mat, "albedo_color:a", 0.0, life).set_ease(Tween.EASE_IN)
	tw.tween_property(mi, "scale", mi.scale * 1.06, life)
	tw.chain().tween_callback(mi.queue_free)


## Ground warning: a ring outline plus a disc that fills up until the hit lands.
func telegraph(pos: Vector3, radius: float, color: Color, duration: float) -> void:
	var outline := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.94
	torus.outer_radius = 1.0
	torus.rings = 48
	torus.ring_segments = 4
	outline.mesh = torus
	var omat := additive(color, 2.0)
	outline.material_override = omat
	outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world().add_child(outline)
	outline.global_position = pos + Vector3.UP * 0.08
	outline.scale = Vector3(radius, 0.2, radius)

	var disc := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 0.02
	disc.mesh = cyl
	var dmat := additive(Color(color.r, color.g, color.b, 0.35), 1.0)
	disc.material_override = dmat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world().add_child(disc)
	disc.global_position = pos + Vector3.UP * 0.06
	disc.scale = Vector3(0.05, 1, 0.05)
	var tw := disc.create_tween()
	tw.tween_property(disc, "scale", Vector3(radius, 1, radius), duration)
	tw.tween_callback(disc.queue_free)
	tw.tween_callback(outline.queue_free)


## Stretched glowing cylinder between two points (beams). Caller owns and frees it.
func make_beam(color: Color, radius: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = 1.0
	cyl.radial_segments = 8
	mi.mesh = cyl
	mi.material_override = additive(color, 2.5)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func place_beam(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var len := maxf(a.distance_to(b), 0.01)
	var dir := (b - a) / len
	var x := dir.cross(Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT).normalized()
	var z := x.cross(dir).normalized()
	mi.global_transform = Transform3D(Basis(x, dir * len, z), (a + b) * 0.5)
