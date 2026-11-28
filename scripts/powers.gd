class_name Powers
extends Node
## Base power set (telekinesis). Pyro/Cryo/Electro subclasses override individual abilities.
## Telekinetic power set. Targets (Enemy, Prop) share a duck-typed tk_* interface:
## tk_center, tk_grab, tk_hold, tk_throw, tk_push, tk_lift, tk_airborne, tk_can_grab, tk_hold_distance.

signal strain_changed(value: float, overloaded: bool)

const TK_COLOR := Color(0.45, 0.82, 1.0)
const COOLDOWNS: Dictionary[StringName, float] = {
	&"push": 0.32, &"grab": 0.25, &"lift": 4.5, &"slam": 2.5, &"shield": 0.6, &"fly": 0.3,
}
## Shared by every kinesis; subclasses that replace cooldown_max still get it.
const DODGE_COOLDOWN := 0.85
## Soft lock: powers snap to an enemy within this angle of the crosshair (plus a size allowance).
const SOFT_LOCK_DEG := 6.0
const SOFT_LOCK_REACH := 70.0
const LOCK_ACQUIRE_DEG := 25.0
const LOCK_BREAK_DIST := 90.0
## Thrown objects steer toward the aim target for this long.
const GUIDE_TIME := 1.0
const GUIDE_RATE := 7.0

var player: Player
var color: Color = TK_COLOR
var cooldown_max: Dictionary[StringName, float] = {}
var beaming := false
var strain := 0.0
var overloaded := false
var cooldowns: Dictionary[StringName, float] = {}

var charging := false
var charge := 0.0
var held: Node3D = null
var slamming := false
var shield_active := false
var caught: Array[Projectile] = []
## Hard lock-on target (camera follows it). Null when not locked.
var lock_target: Enemy = null

## Thrown objects being steered: each entry is [node, target, time_left].
var _guided: Array[Array] = []

var _strain_delay := 0.0
var _aim_timer := 0.0
var _hold_time := 0.0
var _slam_start_y := 0.0
var _slam_hop := 0.0
var _shield_mesh: MeshInstance3D
var _shield_mat: StandardMaterial3D
var _hand_fx: Array[CPUParticles3D] = []
var _nosebleed_warned := false
var _trail: CPUParticles3D


func _ready() -> void:
	if cooldown_max.is_empty():
		cooldown_max = COOLDOWNS.duplicate()
	if not cooldown_max.has(&"dodge"):
		cooldown_max[&"dodge"] = DODGE_COOLDOWN
	for k: StringName in cooldown_max:
		cooldowns[k] = 0.0
	_build_shield()
	_build_hand_fx.call_deferred()


func _build_shield() -> void:
	_shield_mesh = MeshInstance3D.new()
	var s := Fx.low_sphere(1.7, 24)
	_shield_mesh.mesh = s
	_shield_mat = Fx.additive(color, 0.6)
	_shield_mat.albedo_color.a = 0.0
	_shield_mesh.material_override = _shield_mat
	_shield_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shield_mesh.position = Vector3(0, 1.1, 0)
	_shield_mesh.visible = false
	player.add_child.call_deferred(_shield_mesh)


func _build_hand_fx() -> void:
	for hand: Node3D in [player.rig.hand_l, player.rig.hand_r]:
		var p := CPUParticles3D.new()
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.amount = 24
		p.lifetime = 0.35
		p.local_coords = false
		var m := Fx.low_sphere(0.04, 8)
		p.mesh = m
		p.material_override = Fx.additive(color, 2.5)
		p.gravity = Vector3(0, 1.5, 0)
		p.spread = 180.0
		p.initial_velocity_min = 0.3
		p.initial_velocity_max = 1.2
		var curve := Curve.new()
		curve.add_point(Vector2(0, 1))
		curve.add_point(Vector2(1, 0))
		p.scale_amount_curve = curve
		p.emitting = false
		hand.add_child(p)
		_hand_fx.append(p)
	_trail = CPUParticles3D.new()
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.amount = 60
	_trail.lifetime = 0.5
	_trail.local_coords = false
	var tm := Fx.low_sphere(0.12, 8)
	_trail.mesh = tm
	_trail.material_override = Fx.additive(color, 1.6)
	_trail.direction = Vector3.DOWN
	_trail.spread = 15.0
	_trail.initial_velocity_min = 3.0
	_trail.initial_velocity_max = 6.0
	_trail.gravity = Vector3.ZERO
	var tcurve := Curve.new()
	tcurve.add_point(Vector2(0, 1))
	tcurve.add_point(Vector2(1, 0))
	_trail.scale_amount_curve = tcurve
	_trail.position = Vector3(0, 0.3, 0)
	_trail.emitting = false
	player.add_child(_trail)


func wants_aim_facing() -> bool:
	return _aim_timer > 0.0 or charging or held != null or shield_active or beaming


func has_flight() -> bool:
	return true


func can_use(power: StringName) -> bool:
	return Progress.is_unlocked(power) and cooldowns[power] <= 0.0 and not overloaded \
		and not player.dead and player.stun_time <= 0.0


func hand_pos() -> Vector3:
	return player.rig.hand_r.global_position


func alive_enemies() -> Array[Enemy]:
	var out: Array[Enemy] = []
	for n in get_tree().get_nodes_in_group(&"enemies_alive"):
		var e := n as Enemy
		if e and is_instance_valid(e):
			out.append(e)
	return out


func enemies_in_radius(pos: Vector3, radius: float) -> Array[Enemy]:
	var out: Array[Enemy] = []
	for e in alive_enemies():
		if e.tk_center().distance_to(pos) <= radius:
			out.append(e)
	return out


## Alive enemy closest to the view ray within max_angle (radians) and reach.
## The hard-lock target wins whenever it is within reach.
func enemy_near_crosshair(max_angle: float, reach: float) -> Enemy:
	if _lock_valid() and lock_target.tk_center().distance_to(player.chest()) <= reach:
		return lock_target
	return _pick_near_crosshair(max_angle, reach)


## Target that aimed powers and throws snap to: the lock target, else a soft lock near the crosshair.
func aim_target() -> Enemy:
	return enemy_near_crosshair(deg_to_rad(SOFT_LOCK_DEG), SOFT_LOCK_REACH)


func _lock_valid() -> bool:
	return is_instance_valid(lock_target) and not lock_target.dead and lock_target != held \
		and lock_target.tk_center().distance_to(player.chest()) <= LOCK_BREAK_DIST


## Hard lock toggle. Returns the new target (null when released or nothing to lock).
func toggle_lock() -> Enemy:
	if lock_target != null:
		_set_lock(null)
		Sfx.play(&"click", -6.0, 0.8)
		return null
	var t := _pick_near_crosshair(deg_to_rad(LOCK_ACQUIRE_DEG), SOFT_LOCK_REACH)
	_set_lock(t)
	Sfx.play(&"click", -4.0, 1.4 if t else 0.6)
	return t


func _set_lock(t: Enemy) -> void:
	lock_target = t
	player.cam.lock_target = t


## Keep the lock alive; when the target dies, hop to the next enemy near the crosshair.
func _update_lock() -> void:
	if lock_target == null or _lock_valid():
		return
	var was_dead := is_instance_valid(lock_target) and lock_target.dead
	_set_lock(_pick_near_crosshair(deg_to_rad(LOCK_ACQUIRE_DEG), 40.0) if was_dead else null)


func _pick_near_crosshair(max_angle: float, reach: float) -> Enemy:
	var cam_pos := player.cam.camera.global_position
	var fwd := player.cam.forward()
	var best: Enemy = null
	var best_score := INF
	for e in alive_enemies():
		if e == held or e.state == Enemy.State.HELD:
			continue
		var to := e.tk_center() - cam_pos
		var dist := to.length()
		if dist > reach or dist < 0.5:
			continue
		var ang := acos(clampf(to.normalized().dot(fwd), -1.0, 1.0))
		if ang > max_angle + atan2(1.0, dist):
			continue
		var score := ang * 10.0 + dist * 0.02
		if score < best_score:
			best_score = score
			best = e
	return best


func _mult() -> float:
	return Progress.power_mult()


func add_strain(amount: float) -> void:
	var scale := 1.0 / (1.0 + 0.07 * float(Progress.level - 1))
	strain = minf(strain + amount * scale, 100.0)
	_strain_delay = 0.9
	if strain >= 75.0 and not _nosebleed_warned:
		_nosebleed_warned = true
		Progress.toast("Your nose is bleeding... ease off before you overload.")
	if strain >= 100.0 and not overloaded:
		overloaded = true
		drop_everything()
		player.take_hit(6.0)
		Fx.shake(0.5)
		Progress.toast("OVERLOAD!  Powers offline until your head clears.")
	strain_changed.emit(strain, overloaded)


func drop_everything() -> void:
	if held:
		_throw(0.25)
	charging = false
	charge = 0.0
	player.rig.channel = 0.0
	if shield_active:
		_end_shield(false)


func _physics_process(delta: float) -> void:
	for k: StringName in cooldowns:
		cooldowns[k] = maxf(cooldowns[k] - delta, 0.0)
	_aim_timer -= delta
	_strain_delay -= delta
	if _strain_delay <= 0.0 and strain > 0.0:
		strain = maxf(strain - (28.0 if overloaded else 22.0) * delta, 0.0)
		if overloaded and strain <= 30.0:
			overloaded = false
			Progress.toast("Powers back online.")
		strain_changed.emit(strain, overloaded)

	_update_guided(delta)
	if player.dead:
		if lock_target:
			_set_lock(null)
		return
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

	_update_lock()
	_update_slam(delta)
	if captured:
		if Input.is_action_just_pressed(&"lock_on"):
			toggle_lock()
		_handle_push(delta)
		_handle_grab()
		if Input.is_action_just_pressed(&"fly"):
			if Progress.is_unlocked(&"fly"):
				_on_fly_pressed()
			else:
				_locked_msg(&"fly")
		if Input.is_action_just_pressed(&"lift"):
			if can_use(&"lift"):
				_lift()
			elif not Progress.is_unlocked(&"lift"):
				_locked_msg(&"lift")
		if Input.is_action_just_pressed(&"slam"):
			if can_use(&"slam") and not slamming:
				_start_slam()
			elif not Progress.is_unlocked(&"slam"):
				_locked_msg(&"slam")
		_handle_shield(delta)
	_update_hold(delta)
	_update_caught(delta)

	var glowing := charging or held != null or shield_active or beaming
	for p in _hand_fx:
		p.emitting = glowing
	var glow_energy := 0.0
	if glowing:
		glow_energy = 0.12 + charge * 0.5
	player.rig.set_glow(color, glow_energy)
	if _trail:
		_trail.emitting = player.flying
	_tick(delta)


## Per-frame hook for subclasses (zones, beams, timed effects).
func _tick(_delta: float) -> void:
	pass


func _on_fly_pressed() -> void:
	player.toggle_flight()


func _locked_msg(power: StringName) -> void:
	Progress.toast("%s unlocks at LEVEL %d. Use your powers to grow stronger." % [
		Progress.power_name(power), Progress.unlock_level(power)])


# --- PUSH ---------------------------------------------------------------------

func _handle_push(delta: float) -> void:
	if held != null:
		if Input.is_action_just_pressed(&"push"):
			_throw(1.0)
		return
	if Input.is_action_just_pressed(&"push") and can_use(&"push"):
		charging = true
		charge = 0.0
	if not charging:
		return
	charge = minf(charge + delta / 0.85, 1.0)
	player.rig.channel = 0.05 + charge
	if charge >= 1.0:
		Fx.shake(0.02)
	if not Input.is_action_pressed(&"push") or overloaded:
		charging = false
		player.rig.channel = 0.0
		_fire_push(charge)
		charge = 0.0


func _fire_push(c: float) -> void:
	var mult := _mult()
	var reach := (10.0 + 10.0 * c) * (0.85 + 0.15 * mult)
	var half_angle := deg_to_rad(32.0 + 38.0 * c)
	var force := (15.0 + 17.0 * c) * (0.9 + 0.1 * mult)
	var dmg := (12.0 + 30.0 * c) * mult
	add_strain(9.0 + 16.0 * c)
	cooldowns[&"push"] = cooldown_max[&"push"]
	_aim_timer = 1.2
	var origin := player.chest()
	var dir := player.aim_dir_from(origin)

	var hits := 0
	var air_hits := 0
	for n in _targets():
		var center: Vector3 = n.call(&"tk_center")
		var to := center - origin
		var dist := to.length()
		if dist > reach:
			continue
		if dist > 1.8 and to.normalized().dot(dir) < cos(half_angle):
			continue
		var falloff := 1.0 - (dist / reach) * 0.5
		var was_air: bool = n.call(&"tk_airborne")
		var away := (dir * 0.7 + to.normalized() * 0.3).normalized()
		var launch := away * force * falloff + Vector3.UP * (4.5 + 5.0 * c)
		var d := dmg * falloff * (2.0 if was_air else 1.0)
		var counted: bool = n.call(&"tk_push", launch, d, &"push")
		if counted:
			hits += 1
			if was_air:
				air_hits += 1

	if caught.size() > 0:
		_release_caught(dir)

	if air_hits > 0:
		Progress.register_combo("JUGGLE BLAST", 18 * air_hits)
	if hits >= 3:
		Progress.register_combo("CROWD CONTROL", 10 * hits)
	Progress.add_xp(2 + hits * 4 + int(c * 4.0))
	if hits > 0:
		Progress.notify_combat()

	player.rig.play(&"push", 0.55)
	Fx.cone_wave(origin + dir * 0.6, dir, reach, c)
	Fx.shake(0.22 + 0.38 * c)
	Fx.fov_kick(5.0 + 9.0 * c)
	Sfx.play(&"push", -1.0 + 3.0 * c, 1.25 - 0.45 * c)
	if hits > 0 and c > 0.6:
		Fx.hit_stop(0.05 + 0.05 * c)
	if player.flying:
		player.velocity -= dir * (3.0 + 6.0 * c)


func _targets() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for n in get_tree().get_nodes_in_group(&"tk_target"):
		var n3 := n as Node3D
		if n3 and is_instance_valid(n3) and n3 != held:
			out.append(n3)
	return out


# --- GRAB / THROW -------------------------------------------------------------

func _handle_grab() -> void:
	if held == null:
		if Input.is_action_just_pressed(&"grab") and can_use(&"grab") and not charging:
			_try_grab()
	elif Input.is_action_just_released(&"grab"):
		_throw(1.0)


func _update_hold(delta: float) -> void:
	if held == null:
		return
	if not is_instance_valid(held):
		_clear_held()
		return
	_hold_time += delta
	add_strain(5.0 * delta)
	var dist: float = held.call(&"tk_hold_distance")
	var cam_fwd := player.cam.forward()
	var hold_pos := player.global_position + Vector3(0, 2.6, 0) + cam_fwd * dist
	hold_pos.y = maxf(hold_pos.y, player.global_position.y + 1.8)
	held.call(&"tk_hold", hold_pos)


func _try_grab() -> void:
	var cam_pos := player.cam.camera.global_position
	var fwd := player.cam.forward()
	var reach := 32.0 * (0.9 + 0.1 * _mult())
	var best: Node3D = null
	var best_score := INF
	if _lock_valid() and lock_target.tk_center().distance_to(cam_pos) <= reach + 5.0:
		best = lock_target
		best_score = -INF
	for n in _targets():
		if best_score == -INF:
			break
		var center: Vector3 = n.call(&"tk_center")
		var to := center - cam_pos
		var dist := to.length()
		if dist > reach + 5.0 or dist < 0.5:
			continue
		var ang := acos(clampf(to.normalized().dot(fwd), -1.0, 1.0))
		var tolerance := deg_to_rad(9.0) + atan2(1.2, dist)
		if ang > tolerance:
			continue
		var score := ang * 10.0 + dist * 0.02
		if score < best_score:
			best_score = score
			best = n
	if best == null:
		Fx.burst(player.aim_point(40.0), color, 6, 3.0, 0.08, 0.3)
		Sfx.play(&"click", -8.0)
		return
	var ok: bool = best.call(&"tk_can_grab")
	if not ok:
		Progress.toast("Too heavy! Reach LEVEL 3 to lift vehicles.")
		Fx.ring(best.call(&"tk_center") as Vector3, 2.0, Color(1, 0.3, 0.3), 0.3, player.cam.forward())
		return
	held = best
	_hold_time = 0.0
	held.call(&"tk_grab")
	_aim_timer = 0.8
	player.rig.holding = true
	player.rig.play(&"grab", 0.35)
	Sfx.play(&"grab", -3.0)
	var c: Vector3 = held.call(&"tk_center")
	Fx.ring(c, 1.8, color, 0.35, player.cam.forward())
	Fx.burst(c, color, 12, 4.0, 0.08, 0.5, Vector3.UP, 180.0, 2.0)
	Progress.add_xp(2)


func _throw(power_scale: float) -> void:
	if held == null:
		return
	if not is_instance_valid(held):
		_clear_held()
		return
	var c: Vector3 = held.call(&"tk_center")
	var speed := (26.0 + 14.0 * minf(_hold_time, 1.0)) * (0.9 + 0.1 * _mult()) * power_scale
	var target := aim_target()
	var dir := player.aim_dir_from(c, speed)
	held.call(&"tk_throw", dir * speed)
	if target and power_scale >= 0.5:
		_guided.append([held, target, GUIDE_TIME])
	_clear_held()
	cooldowns[&"grab"] = cooldown_max[&"grab"]
	_aim_timer = 0.8
	player.rig.play(&"throw", 0.45)
	Sfx.play(&"whoosh", 0.0, 1.0)
	Fx.shake(0.18)
	Fx.fov_kick(4.0)
	add_strain(6.0)
	Progress.add_xp(3)


func _clear_held() -> void:
	held = null
	player.rig.holding = false


## Telekinetic guidance: thrown objects curve toward their target's predicted position,
## which also cancels gravity drop over long throws. Stops once past the target.
func _update_guided(delta: float) -> void:
	for i in range(_guided.size() - 1, -1, -1):
		var g: Array = _guided[i]
		g[2] = (g[2] as float) - delta
		if g[2] <= 0.0 or not is_instance_valid(g[0]) or not is_instance_valid(g[1]):
			_guided.remove_at(i)
			continue
		var n := g[0] as Node3D
		var t := g[1] as Enemy
		if t.dead or n == held:
			_guided.remove_at(i)
			continue
		var body_enemy := n as Enemy
		var body_rigid := n as RigidBody3D
		if body_enemy and (body_enemy.state != Enemy.State.LAUNCHED or body_enemy.rig.ragdolling):
			_guided.remove_at(i)
			continue
		var vel: Vector3 = body_enemy.velocity if body_enemy else (body_rigid.linear_velocity if body_rigid else Vector3.ZERO)
		var c: Vector3 = n.call(&"tk_center")
		var to := t.tk_center() - c
		var spd := vel.length()
		if to.length() < 1.0 or spd < 4.0 or vel.dot(to) <= 0.0:
			_guided.remove_at(i)
			continue
		var goal := t.tk_center() + t.velocity * (to.length() / spd)
		var want := (goal - c).normalized() * spd
		var nv := vel.lerp(want, 1.0 - exp(-GUIDE_RATE * delta))
		if body_enemy:
			body_enemy.velocity = nv
		elif body_rigid:
			body_rigid.linear_velocity = nv


# --- LIFT -----------------------------------------------------------------------

func _lift() -> void:
	var mult := _mult()
	var radius := 9.0 * (0.85 + 0.15 * mult)
	var duration := 2.6 + 0.2 * mult
	var count := 0
	var origin := player.global_position
	for n in _targets():
		var center: Vector3 = n.call(&"tk_center")
		var flat := Vector2(center.x - origin.x, center.z - origin.z)
		if flat.length() > radius or absf(center.y - origin.y) > 8.0:
			continue
		var did: bool = n.call(&"tk_lift", randf_range(3.0, 5.0), duration)
		if did:
			count += 1
	add_strain(24.0)
	cooldowns[&"lift"] = cooldown_max[&"lift"]
	_aim_timer = 1.0
	player.rig.play(&"lift", 0.9)
	Sfx.play(&"lift", 0.0)
	Sfx.play(&"boom", -10.0, 1.6)
	var ground := Vector3(origin.x, origin.y + 0.15, origin.z)
	Fx.ring(ground, radius, color, 0.6)
	Fx.ring(ground + Vector3.UP * 0.5, radius * 0.7, color, 0.8)
	Fx.burst(ground, color, 40, 9.0, 0.1, 1.0, Vector3.UP, 30.0, 0.0)
	Fx.dust(ground, 24, 9.0)
	Fx.shake(0.3)
	if count >= 2:
		Progress.register_combo("MASS LEVITATION", 8 * count)
	Progress.add_xp(4 + count * 3)


# --- SLAM -----------------------------------------------------------------------

func _start_slam() -> void:
	cooldowns[&"slam"] = cooldown_max[&"slam"]
	add_strain(18.0)
	_aim_timer = 0.0
	slamming = true
	player.flying = false
	if player.is_on_floor():
		_slam_hop = 0.28
		player.velocity = Vector3(player.velocity.x * 0.3, 11.0, player.velocity.z * 0.3)
	else:
		_slam_hop = 0.12
		player.velocity = Vector3(player.velocity.x * 0.2, 4.0, player.velocity.z * 0.2)
	_slam_start_y = player.global_position.y
	player.rig.play(&"slam", 4.0)
	player.rig._action_t = 0.0


func _update_slam(delta: float) -> void:
	if not slamming:
		return
	if _slam_hop > 0.0:
		_slam_hop -= delta
		player.velocity.y -= Player.GRAVITY * delta
		_slam_start_y = maxf(_slam_start_y, player.global_position.y)
		player.rig._action_t = 0.0
		if _slam_hop <= 0.0:
			player.velocity = Vector3(player.velocity.x, -48.0, player.velocity.z)
			Sfx.play(&"whoosh", -2.0, 0.6)
		return
	player.velocity.y = -55.0
	if player.is_on_floor():
		slamming = false
		_slam_impact(maxf(_slam_start_y - player.global_position.y, 0.0))


func _slam_impact(height: float) -> void:
	var mult := _mult()
	var h := minf(height, 40.0)
	var radius := (5.0 + h * 0.22) * (0.9 + 0.1 * mult)
	var dmg := (22.0 + h * 2.6) * mult
	var pos := player.global_position
	var hits := 0
	for n in _targets():
		var center: Vector3 = n.call(&"tk_center")
		var to := center - pos
		var dist := to.length()
		if dist > radius:
			continue
		var falloff := 1.0 - dist / radius * 0.6
		var flat := Vector3(to.x, 0, to.z).normalized()
		var launch := flat * (10.0 + h * 0.5) * falloff + Vector3.UP * (9.0 + h * 0.3) * falloff
		var counted: bool = n.call(&"tk_push", launch, dmg * falloff, &"slam")
		if counted:
			hits += 1
		_on_slam_target(n, falloff, h)
	player.rig.play(&"slam", 0.65)
	var ground := pos + Vector3.UP * 0.1
	Fx.ring(ground, radius, color, 0.5, Vector3.UP, 0.15)
	Fx.ring(ground, radius * 1.4, Color(1.0, 0.9, 0.7, 0.5), 0.7, Vector3.UP, 0.05)
	Fx.sphere_flash(ground, radius * 0.4, Color(color.r, color.g, color.b, 0.6), 0.3)
	Fx.dust(ground, 30 + int(h), 10.0 + h * 0.3)
	Fx.burst(ground, Color(0.3, 0.3, 0.32), 20, 12.0, 0.3, 1.2, Vector3.UP, 50.0, -20.0)
	Fx.shake(0.45 + minf(h / 25.0, 0.55))
	Fx.fov_kick(10.0)
	Fx.hit_stop(0.06 + minf(h / 200.0, 0.08))
	Sfx.play(&"boom", 2.0, 1.1 - minf(h / 60.0, 0.4))
	_on_slam_landed(ground, radius, h)
	if h >= 12.0:
		Progress.register_combo(_slam_combo_name(), 30 + int(h))
	Progress.add_xp(4 + hits * 5)
	if hits > 0:
		Progress.notify_combat()


func _on_slam_target(_n: Node3D, _falloff: float, _h: float) -> void:
	pass


func _on_slam_landed(_pos: Vector3, _radius: float, _h: float) -> void:
	pass


func _slam_combo_name() -> String:
	return "METEOR STRIKE"


# --- SHIELD ---------------------------------------------------------------------

func _handle_shield(delta: float) -> void:
	if shield_active:
		add_strain(9.0 * delta)
		_shield_mat.albedo_color.a = 0.18 + 0.06 * sin(Time.get_ticks_msec() * 0.012)
		player.rig.shielding = true
		if not Input.is_action_pressed(&"shield") or overloaded:
			_end_shield(true)
		return
	if Input.is_action_just_pressed(&"shield"):
		if can_use(&"shield"):
			shield_active = true
			_shield_mesh.visible = true
			_shield_mesh.scale = Vector3.ONE * 0.3
			_shield_mesh.create_tween().tween_property(_shield_mesh, "scale", Vector3.ONE, 0.18) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			Sfx.play(&"catch", -4.0, 0.6)
		elif not Progress.is_unlocked(&"shield"):
			_locked_msg(&"shield")


func _end_shield(fire: bool) -> void:
	shield_active = false
	_shield_mesh.visible = false
	player.rig.shielding = false
	cooldowns[&"shield"] = cooldown_max[&"shield"]
	if fire and caught.size() > 0:
		_release_caught(player.aim_dir_from(player.chest()))


func catch_projectile(p: Projectile) -> void:
	caught.append(p)
	Sfx.play(&"catch", -6.0, 1.0 + caught.size() * 0.05)
	Fx.burst(p.global_position, color, 5, 3.0, 0.06, 0.3)
	Progress.add_xp(1)


func _update_caught(_delta: float) -> void:
	for i in range(caught.size() - 1, -1, -1):
		if not is_instance_valid(caught[i]):
			caught.remove_at(i)


func _release_caught(dir: Vector3) -> void:
	var n := caught.size()
	if n == 0:
		return
	var enemies := get_tree().get_nodes_in_group(&"enemies_alive")
	var origin := player.chest()
	var i := 0
	for p in caught:
		if not is_instance_valid(p):
			continue
		var target_dir := dir
		var best_dot := 0.9
		for e in enemies:
			var en := e as Enemy
			var to := en.tk_center() - origin
			var dt := to.normalized().dot(dir)
			if dt > best_dot and to.length() < 60.0:
				best_dot = dt
				target_dir = to.normalized()
		var spread := Vector3(randf_range(-1, 1), randf_range(-0.5, 0.5), randf_range(-1, 1)) * 0.06
		p.release((target_dir + spread).normalized() * 70.0)
		i += 1
	caught.clear()
	Fx.ring(origin, 2.5, color, 0.3, dir)
	Sfx.play(&"shot", 0.0, 0.7)
	Progress.register_combo("RETURN TO SENDER", 8 * n)
