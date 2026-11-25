class_name CityBuilder
extends RefCounted
## Builds a dusk city grid: blocks of towers, a central plaza, parks, roads, lamps and props.

const BLOCK := 36.0
const ROAD := 14.0
const PITCH := BLOCK + ROAD
const HALF_BLOCKS := 3
const BOUND := 190.0

const BUILDING_SHADER := """
shader_type spatial;
uniform vec3 base_color : source_color = vec3(0.5);
uniform float seed = 0.0;
varying vec3 wpos;
varying vec3 wnorm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec3 c = base_color;
	float win = 0.0;
	float lit = 0.0;
	if (abs(wnorm.y) < 0.5 && wpos.y > 2.5) {
		vec2 uv = vec2(abs(wnorm.x) > 0.5 ? wpos.z : wpos.x, wpos.y);
		vec2 cell = fract(uv / vec2(3.0, 3.6));
		vec2 id = floor(uv / vec2(3.0, 3.6));
		win = step(0.18, cell.x) * step(cell.x, 0.82) * step(0.22, cell.y) * step(cell.y, 0.82);
		lit = step(0.62, hash(id + vec2(seed, wnorm.x * 7.0 + wnorm.z * 13.0)));
	}
	if (wpos.y < 0.6) { c *= 0.6; }
	ALBEDO = mix(c, vec3(0.05, 0.07, 0.1), win);
	ROUGHNESS = mix(0.9, 0.12, win);
	METALLIC = win * 0.4;
	EMISSION = win * lit * vec3(1.0, 0.78, 0.45) * 1.4;
}
"""

static var _shader: Shader


static func build(root: Node3D, with_props: bool = true) -> Array[Vector3]:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261124
	if _shader == null:
		_shader = Shader.new()
		_shader.code = BUILDING_SHADER
	var spawn_points: Array[Vector3] = []
	var city := Node3D.new()
	city.name = "City"
	root.add_child(city)

	_ground(city)
	_bounds(city)
	var extent := (HALF_BLOCKS + 0.5) * PITCH
	for i in range(-HALF_BLOCKS, HALF_BLOCKS + 2):
		var c := (i - 0.5) * PITCH
		_road_strip(city, Vector3(c, 0.01, 0), Vector2(ROAD, extent * 2.0))
		_road_strip(city, Vector3(0, 0.012, c), Vector2(extent * 2.0, ROAD))
	for bx in range(-HALF_BLOCKS, HALF_BLOCKS + 1):
		for bz in range(-HALF_BLOCKS, HALF_BLOCKS + 1):
			var center := Vector3(bx * PITCH, 0, bz * PITCH)
			_flat(city, center + Vector3(0, 0.03, 0), Vector2(BLOCK + 3.0, BLOCK + 3.0), Color(0.42, 0.42, 0.44))
			spawn_points.append(center + Vector3(PITCH * 0.5, 0.2, 0))
			spawn_points.append(center + Vector3(0, 0.2, PITCH * 0.5))
			if bx == 0 and bz == 0:
				if with_props:
					_plaza(city, center, rng)
			elif (absi(bx) + absi(bz)) % 4 == 1 and rng.randf() < 0.55:
				_park(city, center, rng)
			else:
				_block(city, center, rng, maxi(absi(bx), absi(bz)))
			_lamps(city, center, rng)
			if with_props:
				_street_props(city, center, rng)
	return spawn_points


static func _static_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	body.add_child(mi)
	parent.add_child(body)
	return body


static func _plain(c: Color, rough: float = 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


static func _ground(parent: Node3D) -> void:
	_static_box(parent, Vector3(600, 2, 600), Vector3(0, -1, 0), _plain(Color(0.16, 0.16, 0.17), 0.95))


static func _bounds(parent: Node3D) -> void:
	for s: Vector3 in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var body := StaticBody3D.new()
		body.collision_layer = 1
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(4, 400, 400) if s.x != 0.0 else Vector3(400, 400, 4)
		cs.shape = shape
		body.add_child(cs)
		body.position = s * BOUND + Vector3(0, 150, 0)
		parent.add_child(body)


static func _flat(parent: Node3D, pos: Vector3, size: Vector2, c: Color) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	mi.material_override = _plain(c)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


static func _road_strip(parent: Node3D, pos: Vector3, size: Vector2) -> void:
	_flat(parent, pos, size, Color(0.1, 0.1, 0.11))
	var along_z := size.y > size.x
	var length := size.y if along_z else size.x
	var dash_mat := _plain(Color(0.85, 0.8, 0.5))
	var count := int(length / 8.0)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var dash := PlaneMesh.new()
	dash.size = Vector2(0.25, 3.0) if along_z else Vector2(3.0, 0.25)
	mm.mesh = dash
	mm.instance_count = count
	for i in count:
		var off := -length * 0.5 + 4.0 + i * 8.0
		var p := pos + (Vector3(0, 0.01, off) if along_z else Vector3(off, 0.01, 0))
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = dash_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)


static func _building_mat(rng: RandomNumberGenerator) -> ShaderMaterial:
	var palette: Array[Color] = [
		Color(0.55, 0.52, 0.48), Color(0.4, 0.42, 0.46), Color(0.62, 0.5, 0.4),
		Color(0.3, 0.32, 0.36), Color(0.5, 0.36, 0.3), Color(0.7, 0.68, 0.62),
	]
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter(&"base_color", palette[rng.randi() % palette.size()])
	m.set_shader_parameter(&"seed", rng.randf() * 100.0)
	return m


static func _block(parent: Node3D, center: Vector3, rng: RandomNumberGenerator, ring: int) -> void:
	var layout := rng.randi() % 3
	var tall := 1.0 + ring * 0.25
	var rects: Array[Rect2] = []
	match layout:
		0:
			rects.append(Rect2(-16, -16, 32, 32))
		1:
			rects.append(Rect2(-16, -16, 15, 32))
			rects.append(Rect2(1, -16, 15, 32))
		_:
			rects.append(Rect2(-16, -16, 15, 15))
			rects.append(Rect2(1, -16, 15, 15))
			rects.append(Rect2(-16, 1, 15, 15))
			rects.append(Rect2(1, 1, 15, 15))
	for r in rects:
		var inset := rng.randf_range(0.0, 2.5)
		var w := r.size.x - inset * 2.0
		var d := r.size.y - inset * 2.0
		var h := rng.randf_range(10.0, 34.0) * tall
		var pos := center + Vector3(r.position.x + r.size.x * 0.5, h * 0.5, r.position.y + r.size.y * 0.5)
		var mat := _building_mat(rng)
		_static_box(parent, Vector3(w, h, d), pos, mat)
		if rng.randf() < 0.6:
			var rh := rng.randf_range(2.0, 5.0)
			_static_box(parent, Vector3(w * 0.4, rh, d * 0.4),
				pos + Vector3(rng.randf_range(-w, w) * 0.2, h * 0.5 + rh * 0.5, rng.randf_range(-d, d) * 0.2),
				_plain(Color(0.25, 0.26, 0.28)))


static func _park(parent: Node3D, center: Vector3, rng: RandomNumberGenerator) -> void:
	_flat(parent, center + Vector3(0, 0.05, 0), Vector2(BLOCK - 2.0, BLOCK - 2.0), Color(0.18, 0.32, 0.16))
	var trunk_mat := _plain(Color(0.3, 0.2, 0.12))
	var leaf_mat := _plain(Color(0.16, 0.38, 0.14))
	for i in 9:
		var p := center + Vector3(rng.randf_range(-14, 14), 0, rng.randf_range(-14, 14))
		var h := rng.randf_range(3.0, 5.5)
		var body := _static_box(parent, Vector3(0.5, h, 0.5), p + Vector3(0, h * 0.5, 0), trunk_mat)
		var crown := MeshInstance3D.new()
		var r := rng.randf_range(1.6, 2.6)
		crown.mesh = Fx.low_sphere(1.0, 10)
		crown.scale = Vector3(r, r * 0.9, r)
		crown.material_override = leaf_mat
		crown.position = Vector3(0, h * 0.5 + r * 0.6, 0)
		crown.visibility_range_end = 140.0
		body.add_child(crown)
		(body.get_child(1) as MeshInstance3D).visibility_range_end = 140.0


static func _lamps(parent: Node3D, center: Vector3, rng: RandomNumberGenerator) -> void:
	var pole := _plain(Color(0.15, 0.15, 0.17))
	var bulb := StandardMaterial3D.new()
	bulb.albedo_color = Color(1, 0.85, 0.6)
	bulb.emission_enabled = true
	bulb.emission = Color(1, 0.8, 0.5)
	bulb.emission_energy_multiplier = 4.0
	var near_center := center.length() < PITCH * 1.5
	var corners: Array[Vector3] = [Vector3(1, 0, 1), Vector3(-1, 0, 1), Vector3(1, 0, -1), Vector3(-1, 0, -1)]
	for c in corners:
		var p := center + c * (BLOCK * 0.5 + 0.8)
		var body := _static_box(parent, Vector3(0.2, 6.0, 0.2), p + Vector3(0, 3.0, 0), pole)
		var head := MeshInstance3D.new()
		var hm := BoxMesh.new()
		hm.size = Vector3(0.6, 0.2, 0.6)
		head.mesh = hm
		head.material_override = bulb
		head.position = Vector3(0, 3.0, 0)
		head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		head.visibility_range_end = 120.0
		body.add_child(head)
		var pole_mi := body.get_child(1) as MeshInstance3D
		pole_mi.visibility_range_end = 120.0
		pole_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if near_center and rng.randf() < 0.7:
			var light := OmniLight3D.new()
			light.light_color = Color(1, 0.8, 0.55)
			light.light_energy = 2.0
			light.omni_range = 14.0
			light.position = Vector3(0, 2.6, 0)
			body.add_child(light)


static func _spawn_prop(parent: Node3D, t: Prop.Type, pos: Vector3, yaw: float) -> Prop:
	var p := Prop.new()
	p.type = t
	p.position = pos
	p.rotation = Vector3(0, yaw, 0)
	parent.add_child(p)
	return p


static func _plaza(parent: Node3D, center: Vector3, rng: RandomNumberGenerator) -> void:
	_flat(parent, center + Vector3(0, 0.05, 0), Vector2(BLOCK - 1.0, BLOCK - 1.0), Color(0.5, 0.48, 0.45))
	var stone := _plain(Color(0.6, 0.58, 0.55))
	_static_box(parent, Vector3(6, 0.8, 6), center + Vector3(0, 0.4, -10), stone)
	_static_box(parent, Vector3(1.2, 4.0, 1.2), center + Vector3(0, 2.8, -10), stone)
	for i in 10:
		var p := center + Vector3(rng.randf_range(-15, 15), 0.05, rng.randf_range(-6, 15))
		_spawn_prop(parent, Prop.Type.CRATE, p, rng.randf() * TAU)
	for i in 6:
		var p := center + Vector3(rng.randf_range(-15, 15), 0.05, rng.randf_range(-15, 15))
		_spawn_prop(parent, Prop.Type.BARREL, p, 0.0)
	for i in 5:
		var p := center + Vector3(rng.randf_range(-14, 14), 0.05, rng.randf_range(-14, 14))
		_spawn_prop(parent, Prop.Type.EXPLOSIVE, p, 0.0)
	for i in 3:
		var base := center + Vector3(rng.randf_range(-8, 8), 0.05, rng.randf_range(4, 12))
		for s in 3:
			_spawn_prop(parent, Prop.Type.CRATE, base + Vector3(0, s * 1.12, 0), 0.0)


static func _street_props(parent: Node3D, center: Vector3, rng: RandomNumberGenerator) -> void:
	if center.length() > PITCH * 2.2:
		return
	for side: float in [1.0, -1.0]:
		if rng.randf() < 0.65:
			var p := center + Vector3(BLOCK * 0.5 + 3.0, 0.1, rng.randf_range(-12, 12)) * Vector3(side, 1, 1)
			_spawn_prop(parent, Prop.Type.CAR, p, PI * 0.5 + (0.0 if side > 0 else PI))
		if rng.randf() < 0.65:
			var p2 := center + Vector3(rng.randf_range(-12, 12), 0.1, (BLOCK * 0.5 + 3.0) * side)
			_spawn_prop(parent, Prop.Type.CAR, p2, 0.0 if side > 0 else PI)
	if rng.randf() < 0.5:
		var p3 := center + Vector3(BLOCK * 0.5 + 1.0, 0.05, BLOCK * 0.5 - 2.0)
		_spawn_prop(parent, Prop.Type.EXPLOSIVE, p3, 0.0)
		_spawn_prop(parent, Prop.Type.BARREL, p3 + Vector3(1.0, 0, 0.3), 0.0)
