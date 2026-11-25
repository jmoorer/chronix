class_name Projectile
extends Node3D
## Raycast-stepped projectile (no tunnelling). Can be caught by the player's shield and fired back.

enum Kind { BULLET, BOLT }

var kind: Kind = Kind.BULLET
var velocity := Vector3.ZERO
var damage := 6.0
var knock := 1.5
var from_enemy := true
var caught := false
var life := 4.0

var _orbit := 0.0
var _orbit_r := 1.3
var _orbit_y := 0.0
var _mat: StandardMaterial3D
var _player: Player


static func spawn(parent: Node, pos: Vector3, vel: Vector3, dmg: float, k: Kind,
		enemy_shot: bool, knockback: float) -> Projectile:
	var p := Projectile.new()
	p.kind = k
	p.velocity = vel
	p.damage = dmg
	p.from_enemy = enemy_shot
	p.knock = knockback
	parent.add_child(p)
	p.global_position = pos
	return p


func _ready() -> void:
	_player = get_tree().get_first_node_in_group(&"player") as Player
	var mi := MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if kind == Kind.BULLET:
		var c := CapsuleMesh.new()
		c.radius = 0.04
		c.height = 0.6
		mi.mesh = c
		mi.rotation = Vector3(deg_to_rad(90.0), 0, 0)
		_mat = Fx.additive(Color(1.0, 0.8, 0.35), 3.0)
	else:
		var s := SphereMesh.new()
		s.radius = 0.28
		s.height = 0.56
		mi.mesh = s
		_mat = Fx.additive(Enemy.ESPER_COLOR, 2.5)
		var trail := CPUParticles3D.new()
		trail.amount = 30
		trail.lifetime = 0.4
		trail.local_coords = false
		var tm := SphereMesh.new()
		tm.radius = 0.1
		tm.height = 0.2
		trail.mesh = tm
		trail.material_override = Fx.additive(Enemy.ESPER_COLOR, 1.5)
		trail.gravity = Vector3.ZERO
		trail.initial_velocity_max = 0.5
		var curve := Curve.new()
		curve.add_point(Vector2(0, 1))
		curve.add_point(Vector2(1, 0))
		trail.scale_amount_curve = curve
		add_child(trail)
	mi.material_override = _mat
	add_child(mi)


func release(vel: Vector3) -> void:
	caught = false
	from_enemy = false
	velocity = vel
	damage *= 3.0
	knock = 9.0
	life = 3.0
	_mat.albedo_color = Color(Powers.TK_COLOR.r * 3.0, Powers.TK_COLOR.g * 3.0, Powers.TK_COLOR.b * 3.0, 1.0)


func _physics_process(delta: float) -> void:
	if caught:
		_update_orbit(delta)
		return
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	if from_enemy and is_instance_valid(_player) and _player.powers.shield_active:
		if global_position.distance_to(_player.chest()) < 1.9:
			_catch()
			return
	if kind == Kind.BOLT and from_enemy and is_instance_valid(_player):
		var want := (_player.chest() - global_position).normalized() * velocity.length()
		velocity = velocity.lerp(want, 1.0 - exp(-1.2 * delta))

	var next := global_position + velocity * delta
	var mask := 1 | (2 if from_enemy else 12)
	var q := PhysicsRayQueryParameters3D.create(global_position, next, mask)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		global_position = next
		_orient()
		return
	var pos: Vector3 = hit["position"]
	var collider: Object = hit["collider"]
	var dir := velocity.normalized()
	if from_enemy and collider is Player:
		(collider as Player).take_hit(damage, dir * knock + Vector3.UP * knock * 0.3)
	elif not from_enemy and collider is Enemy:
		var e := collider as Enemy
		e.tk_push(dir * knock + Vector3.UP * 3.0, damage, &"bullet")
	elif not from_enemy and collider is Prop:
		(collider as Prop).tk_push(dir * 6.0, damage, &"bullet")
	var col := Enemy.ESPER_COLOR if kind == Kind.BOLT else Color(1.0, 0.85, 0.5)
	if not from_enemy:
		col = Powers.TK_COLOR
	Fx.burst(pos, col, 6 if kind == Kind.BULLET else 14, 5.0, 0.06, 0.25, -dir, 60.0, -10.0)
	if kind == Kind.BOLT:
		Fx.sphere_flash(pos, 1.2, col, 0.2)
	queue_free()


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
