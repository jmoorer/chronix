class_name Projectile
extends Node3D
## Raycast-stepped projectile (no tunnelling). Elemental kinds, piercing, arcs, explosions.
## Player shots can override hit behaviour with on_hit_enemy(enemy, pos) and on_impact(pos).

enum Kind { BULLET, BOLT, FIRE, ICE, LANCE, GRENADE }

const FIRE_COLOR := Color(1.0, 0.45, 0.12)
const ICE_COLOR := Color(0.7, 0.95, 1.0)

var kind: Kind = Kind.BULLET
var velocity := Vector3.ZERO
var damage := 6.0
var knock := 1.5
var from_enemy := true
var shooter: Node3D = null
var caught := false
var life := 4.0
var gravity := 0.0
var explode_radius := 0.0
var pierce := 0
var size := 1.0
var homing := 0.0
var on_hit_enemy: Callable
var on_impact: Callable

var _orbit := 0.0
var _orbit_r := 1.3
var _orbit_y := 0.0
var _mat: StandardMaterial3D
var _player: Player
var _exclude: Array[RID] = []


static func spawn(parent: Node, pos: Vector3, vel: Vector3, dmg: float, k: Kind,
		enemy_shot: bool, knockback: float) -> Projectile:
	var p := Projectile.new()
	p.kind = k
	p.velocity = vel
	p.damage = dmg
	p.from_enemy = enemy_shot
	p.knock = knockback
	match k:
		Kind.BOLT:
			p.homing = 1.2
		Kind.GRENADE:
			p.gravity = 18.0
			p.explode_radius = 4.0
			p.life = 2.2
		Kind.FIRE:
			if enemy_shot:
				p.explode_radius = 2.5
	parent.add_child(p)
	p.global_position = pos
	return p


static func color_of(k: Kind) -> Color:
	match k:
		Kind.BOLT:
			return Enemy.ESPER_COLOR
		Kind.FIRE:
			return FIRE_COLOR
		Kind.ICE, Kind.LANCE:
			return ICE_COLOR
		Kind.GRENADE:
			return Color(1.0, 0.3, 0.2)
	return Color(1.0, 0.8, 0.35)


func _ready() -> void:
	add_to_group(&"projectiles")
	_player = get_tree().get_first_node_in_group(&"player") as Player
	var mi := MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var col := color_of(kind)
	match kind:
		Kind.BULLET:
			var c := CapsuleMesh.new()
			c.radius = 0.04
			c.height = 0.6
			mi.mesh = c
			mi.rotation = Vector3(deg_to_rad(90.0), 0, 0)
			_mat = Fx.additive(col, 3.0)
		Kind.ICE, Kind.LANCE:
			var b := BoxMesh.new()
			b.size = Vector3(0.09, 0.09, 0.7) if kind == Kind.ICE else Vector3(0.18, 0.18, 1.8)
			mi.mesh = b
			mi.rotation = Vector3(0, 0, deg_to_rad(45.0))
			_mat = Fx.additive(col, 2.0)
			_add_trail(col, 0.05, 16)
		Kind.GRENADE:
			var g := Fx.low_sphere(0.16, 12)
			mi.mesh = g
			_mat = StandardMaterial3D.new()
			_mat.albedo_color = Color(0.15, 0.17, 0.12)
			_mat.emission_enabled = true
			_mat.emission = Color(1, 0.1, 0.05)
			_mat.emission_energy_multiplier = 1.0
		_:
			var s := Fx.low_sphere(0.28 * size, 12)
			mi.mesh = s
			_mat = Fx.additive(col, 2.5)
			_add_trail(col, 0.1 * size, 30)
	mi.material_override = _mat
	add_child(mi)


func _add_trail(col: Color, radius: float, amount: int) -> void:
	var trail := CPUParticles3D.new()
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trail.amount = amount
	trail.lifetime = 0.4
	trail.local_coords = false
	var tm := Fx.low_sphere(radius, 8)
	trail.mesh = tm
	trail.material_override = Fx.additive(col, 1.5)
	trail.gravity = Vector3(0, 2.0 if kind == Kind.FIRE else 0.0, 0)
	trail.initial_velocity_max = 0.5
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0))
	trail.scale_amount_curve = curve
	add_child(trail)


## Seconds until this hostile shot reaches `target`, or INF if it isn't hostile or will miss by more than `margin`.
func threat_eta(target: Vector3, margin: float) -> float:
	if not from_enemy or caught:
		return INF
	if kind == Kind.GRENADE:
		var land := global_position + velocity * life + Vector3.DOWN * 0.5 * gravity * life * life
		return life if land.distance_to(target) < explode_radius + margin else INF
	var v2 := velocity.length_squared()
	if v2 < 0.01:
		return INF
	var rel := target - global_position
	var t := rel.dot(velocity) / v2
	if t < 0.0:
		return INF
	return t if (rel - velocity * t).length() < margin + explode_radius else INF


## Telekinetic return: caught shot is fired back as the player's.
func release(vel: Vector3) -> void:
	caught = false
	from_enemy = false
	velocity = vel
	gravity = 0.0
	homing = 0.0
	damage *= 3.0
	knock = 9.0
	life = 3.0
	var c := Progress.theme_color()
	_mat.albedo_color = Color(c.r * 3.0, c.g * 3.0, c.b * 3.0, 1.0)


func _physics_process(delta: float) -> void:
	if caught:
		_update_orbit(delta)
		return
	life -= delta
	if life <= 0.0:
		if kind == Kind.GRENADE:
			_impact(global_position)
		queue_free()
		return
	if from_enemy and is_instance_valid(_player) and _player.powers.shield_active:
		if global_position.distance_to(_player.chest()) < 1.9:
			_catch()
			return
	if homing > 0.0 and from_enemy and is_instance_valid(_player):
		var want := (_player.chest() - global_position).normalized() * velocity.length()
		velocity = velocity.lerp(want, 1.0 - exp(-homing * delta))
	velocity.y -= gravity * delta

	var next := global_position + velocity * delta
	var mask := 1 | (2 if from_enemy else 12)
	var q := PhysicsRayQueryParameters3D.create(global_position, next, mask)
	q.exclude = _exclude
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		global_position = next
		_orient()
		return
	var pos: Vector3 = hit["position"]
	var collider: Object = hit["collider"]
	var dir := velocity.normalized()
	if from_enemy and collider is Player:
		var pl := collider as Player
		if explode_radius <= 0.0:
			pl.take_hit(damage, dir * knock + Vector3.UP * knock * 0.3)
			_apply_player_status(pl)
	elif not from_enemy and collider is Enemy:
		var e := collider as Enemy
		if on_hit_enemy.is_valid():
			on_hit_enemy.call(e, pos)
		else:
			e.tk_push(dir * knock + Vector3.UP * 3.0, damage, &"bullet")
		if pierce > 0:
			pierce -= 1
			_exclude.append(e.get_rid())
			Fx.burst(pos, color_of(kind), 6, 5.0, 0.06, 0.25, -dir, 60.0, -10.0)
			global_position = pos + dir * 0.1
			return
	elif not from_enemy and collider is Prop:
		(collider as Prop).tk_push(dir * 6.0, damage, &"fire" if kind == Kind.FIRE else &"bullet")
	elif kind == Kind.GRENADE and not (collider is Player):
		velocity = velocity.bounce((hit["normal"] as Vector3)) * 0.4
		global_position = pos + (hit["normal"] as Vector3) * 0.2
		return
	_impact(pos)
	queue_free()


func _impact(pos: Vector3) -> void:
	var dir := velocity.normalized()
	var col := color_of(kind)
	if not from_enemy and kind == Kind.BULLET:
		col = Progress.theme_color()
	Fx.burst(pos, col, 6 if kind == Kind.BULLET else 14, 5.0, 0.06, 0.25, -dir, 60.0, -10.0)
	if on_impact.is_valid():
		on_impact.call(pos)
	elif from_enemy and explode_radius > 0.0:
		_enemy_explode(pos)
	elif kind == Kind.BOLT:
		Fx.sphere_flash(pos, 1.2, col, 0.2)


func _enemy_explode(pos: Vector3) -> void:
	var col := color_of(kind)
	Fx.sphere_flash(pos, explode_radius * 0.7, col, 0.3)
	Fx.ring(pos + Vector3.UP * 0.1, explode_radius, col, 0.35)
	Fx.burst(pos, col, 18, 8.0, 0.14, 0.5)
	Sfx.play(&"boom", -6.0, 1.4)
	if is_instance_valid(_player) and _player.chest().distance_to(pos) < explode_radius + 0.6:
		var away := (_player.chest() - pos).normalized()
		_player.take_hit(damage, away * knock + Vector3.UP * 4.0)
		_apply_player_status(_player)


func _apply_player_status(pl: Player) -> void:
	match kind:
		Kind.FIRE:
			pl.apply_burn(3.0)
		Kind.ICE, Kind.LANCE:
			pl.apply_chill(0.35)


func _orient() -> void:
	var v := velocity.normalized()
	if v.length() < 0.5:
		return
	var up := Vector3.UP if absf(v.dot(Vector3.UP)) < 0.95 else Vector3.FORWARD
	look_at(global_position + v, up)


func _catch() -> void:
	caught = true
	_orbit = randf() * TAU
	_orbit_r = randf_range(1.1, 1.6)
	_orbit_y = randf_range(-0.4, 0.6)
	_player.powers.catch_projectile(self)


func _update_orbit(delta: float) -> void:
	if not is_instance_valid(_player):
		queue_free()
		return
	_orbit += delta * 3.5
	var goal := _player.chest() + Vector3(cos(_orbit) * _orbit_r, _orbit_y + sin(_orbit * 2.0) * 0.15, sin(_orbit) * _orbit_r)
	global_position = global_position.lerp(goal, 1.0 - exp(-12.0 * delta))
	velocity = Vector3(-sin(_orbit), 0, cos(_orbit))
	_orient()
