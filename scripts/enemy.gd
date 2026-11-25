class_name Enemy
extends CharacterBody3D
## Human enemy. Combat AI is a small FSM; LAUNCHED/HELD/LIFTED are telekinesis-driven states.

signal killed(enemy: Enemy)

enum Kind { THUG, COP, ESPER }
enum State { IDLE, COMBAT, LAUNCHED, HELD, LIFTED }

const GRAVITY := 22.0
const ESPER_COLOR := Color(0.8, 0.35, 1.0)

var kind: Kind = Kind.THUG
var state: State = State.IDLE
var hp := 60.0
var max_hp := 60.0
var dead := false
var speed := 5.0
var tier := 0
var elite := false
var dmg_mult := 1.0
var rate_mult := 1.0
var rig: DummyRig
var player: Player

var _attack_cd := 1.5
var _windup := -1.0
var _state_time := 0.0
var _strafe_dir := 1.0
var _strafe_timer := 0.0
var _dash_cd := 3.0
var _shove_cd := 2.0
var _lift_target_y := 0.0
var _lift_time := 0.0
var _hold_target := Vector3.ZERO
var _impact_cd := 0.0
var _bowl_cd := 0.0
var _dead_time := 0.0
var _stuck_time := 0.0
var _unstick_time := 0.0
var _thrown := false
var _wander_target := Vector3.ZERO
var _wander_timer := 0.0


func _ready() -> void:
	add_to_group(&"enemies")
	add_to_group(&"enemies_alive")
	add_to_group(&"tk_target")
	collision_layer = 4
	collision_mask = 1 | 2 | 4 | 8
	floor_snap_length = 0.25
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	shape.shape = cap
	shape.position = Vector3(0, 0.9, 0)
	add_child(shape)

	rig = DummyRig.new()
	match kind:
		Kind.THUG:
			max_hp = 55.0
			speed = 5.8
			var shirts: Array[Color] = [Color(0.6, 0.2, 0.18), Color(0.3, 0.32, 0.3), Color(0.55, 0.45, 0.2), Color(0.2, 0.35, 0.25)]
			rig.body_color = shirts[randi() % shirts.size()]
			rig.limb_color = Color(0.8, 0.68, 0.5).darkened(randf_range(0.0, 0.5))
			rig.accent_color = Color(0.16, 0.18, 0.24)
		Kind.COP:
			max_hp = 70.0
			speed = 5.2
			rig.body_color = Color(0.12, 0.18, 0.42)
			rig.limb_color = Color(0.8, 0.68, 0.5).darkened(randf_range(0.0, 0.5))
			rig.accent_color = Color(0.06, 0.07, 0.14)
			rig.hat = true
			rig.has_gun = true
			_attack_cd = randf_range(1.0, 2.0)
		Kind.ESPER:
			max_hp = 160.0
			speed = 6.5
			rig.body_color = Color(0.16, 0.1, 0.22)
			rig.limb_color = Color(0.75, 0.62, 0.5)
			rig.accent_color = Color(0.1, 0.06, 0.14)
			rig.glow_color = Color(ESPER_COLOR.r, ESPER_COLOR.g, ESPER_COLOR.b, 1.0)
			rig.hover = true
			_attack_cd = 2.5
	_apply_scaling()
	hp = max_hp
	add_child(rig)
	if elite:
		rig.scale = Vector3.ONE * 1.12
		var tag := Label3D.new()
		tag.text = "ELITE"
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.font_size = 40
		tag.outline_size = 10
		tag.modulate = Color(1.0, 0.8, 0.25)
		tag.pixel_size = 0.006
		tag.position = Vector3(0, 2.35, 0)
		add_child(tag)
	_strafe_dir = 1.0 if randf() > 0.5 else -1.0
	_wander_target = global_position


## Enemies are rolled against the player's level when they spawn.
func _apply_scaling() -> void:
	tier = Progress.level - 1
	elite = randf() < minf(0.07 * tier, 0.45)
	var hp_mult := 1.0 + 0.2 * tier
	dmg_mult = 1.0 + 0.12 * tier
	rate_mult = maxf(1.0 - 0.04 * tier, 0.65)
	speed *= 1.0 + minf(0.025 * tier, 0.2)
	if elite:
		hp_mult *= 1.7
		dmg_mult *= 1.3
		rate_mult *= 0.85
		speed *= 1.08
		if kind == Kind.ESPER:
			rig.glow_color = Color(1.0, 0.25, 0.45, 1.0)
		else:
			rig.glow_color = Color(1.0, 0.75, 0.2, 1.0)
	max_hp *= hp_mult


func _xp(base: float) -> int:
	return int(base * (1.0 + 0.1 * tier) * (2.0 if elite else 1.0))


func tk_center() -> Vector3:
	return global_position + Vector3(0, 1.0, 0)


func tk_airborne() -> bool:
	return state == State.LAUNCHED or state == State.LIFTED or state == State.HELD or not is_on_floor()


func tk_can_grab() -> bool:
	return true


func tk_hold_distance() -> float:
	return 3.6


func tk_grab() -> void:
	_hold_target = global_position
	_set_state(State.HELD)
	_thrown = false
	rig.struggle = not dead
	rig.tumbling = false
	rig.set_glow(Powers.TK_COLOR, 0.3)
	floor_snap_length = 0.0
	_aggro()


func tk_hold(pos: Vector3) -> void:
	_hold_target = pos - Vector3(0, 1.0, 0)


func tk_throw(vel: Vector3) -> void:
	rig.struggle = false
	rig.set_glow(Color.BLACK, 0.0)
	_thrown = true
	_launch(vel)


func tk_push(vel: Vector3, dmg: float, source: StringName) -> bool:
	if dead:
		_launch(vel * 1.2)
		return false
	take_damage(dmg, source)
	_launch(vel)
	return true


func tk_lift(height: float, duration: float) -> bool:
	if state == State.HELD:
		return false
	_set_state(State.LIFTED)
	_lift_target_y = global_position.y + height
	_lift_time = duration
	rig.struggle = not dead
	rig.tumbling = false
	rig.set_glow(Powers.TK_COLOR, 0.25)
	floor_snap_length = 0.0
	_aggro()
	return not dead


func take_damage(dmg: float, source: StringName = &"") -> void:
	if dead or dmg <= 0.0:
		return
	hp -= dmg
	rig.flash(Color.WHITE, 3.0)
	var big := dmg >= 40.0
	Fx.damage_number(tk_center() + Vector3.UP * 0.8, dmg, Color(1, 0.85, 0.3) if big else Color.WHITE, big)
	Fx.burst(tk_center(), Color(0.9, 0.9, 0.95), 6, 5.0, 0.08, 0.35)
	Sfx.play(&"hit", -4.0, 1.0 + randf() * 0.2)
	Progress.notify_combat()
	if kind == Kind.COP or source != &"":
		Progress.add_heat(0.03)
	_aggro()
	if hp <= 0.0:
		_die()
	elif state == State.COMBAT or state == State.IDLE:
		rig.play(&"hurt", 0.3)


func _aggro() -> void:
	if state == State.IDLE:
		_set_state(State.COMBAT)
	for e in get_tree().get_nodes_in_group(&"enemies_alive"):
		var en := e as Enemy
		if en != self and en.state == State.IDLE and en.global_position.distance_to(global_position) < 22.0:
			en._set_state(State.COMBAT)


func _set_state(s: State) -> void:
	state = s
	_state_time = 0.0
	_windup = -1.0
	rig.aiming = false


func _launch(vel: Vector3) -> void:
	if state == State.HELD and not _thrown:
		rig.struggle = false
		rig.set_glow(Color.BLACK, 0.0)
	state = State.LAUNCHED
	_state_time = 0.0
	_windup = -1.0
	rig.aiming = false
	rig.struggle = false
	velocity = vel
	floor_snap_length = 0.0
	if vel.length() > 4.0:
		rig.start_tumble()
	if not _thrown:
		rig.set_glow(Color.BLACK, 0.0)


func _die() -> void:
	dead = true
	hp = 0.0
	remove_from_group(&"enemies_alive")
	collision_layer = 16
	collision_mask = 1
	rig.dead = true
	rig.struggle = false
	rig.aiming = false
	rig.hover = false
	Progress.kills += 1
	match kind:
		Kind.THUG:
			Progress.add_xp(_xp(22))
			Progress.add_heat(0.3)
		Kind.COP:
			Progress.add_xp(_xp(30))
			Progress.add_heat(0.55)
		Kind.ESPER:
			Progress.add_xp(_xp(60))
			Progress.add_heat(0.8)
			Progress.register_combo("ESPER DOWN", 50)
			Fx.sphere_flash(tk_center(), 3.0, ESPER_COLOR, 0.5)
	if elite:
		Progress.register_combo("ELITE TAKEDOWN", 20)
	Fx.burst(tk_center(), Color(1, 1, 1), 16, 7.0, 0.1, 0.5)
	if state == State.COMBAT or state == State.IDLE:
		state = State.LAUNCHED
		velocity += Vector3.UP * 2.0
	killed.emit(self)


func _physics_process(delta: float) -> void:
	_state_time += delta
	_impact_cd -= delta
	_bowl_cd -= delta
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group(&"player") as Player
	match state:
		State.IDLE:
			_idle(delta)
		State.COMBAT:
			_combat(delta)
		State.LAUNCHED:
			_ballistic(delta)
		State.HELD:
			_held(delta)
		State.LIFTED:
			_lifted(delta)
	if dead:
		_dead_time += delta
		if _dead_time > 25.0:
			queue_free()


# --- movement helpers -----------------------------------------------------------

func _move_ground(wish: Vector3, spd: float, delta: float) -> void:
	if _unstick_time > 0.0:
		_unstick_time -= delta
		wish = (wish + wish.cross(Vector3.UP) * _strafe_dir * 2.0).normalized()
	var tv := wish * spd
	var t := 1.0 - exp(-10.0 * delta)
	velocity.x = lerpf(velocity.x, tv.x, t)
	velocity.z = lerpf(velocity.z, tv.z, t)
	if is_on_floor():
		velocity.y = -1.0
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	var actual := Vector2(get_real_velocity().x, get_real_velocity().z).length()
	if wish.length() > 0.1 and actual < spd * 0.25:
		_stuck_time += delta
		if _stuck_time > 0.5:
			_unstick_time = 1.0
			_stuck_time = 0.0
			_strafe_dir *= -1.0
	else:
		_stuck_time = 0.0
	rig.move_speed = actual


func _face(dir: Vector3, delta: float) -> void:
	if Vector2(dir.x, dir.z).length() < 0.01:
		return
	rig.rotation.y = lerp_angle(rig.rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-10.0 * delta))


func _has_los() -> bool:
	var q := PhysicsRayQueryParameters3D.create(tk_center() + Vector3.UP * 0.4, player.chest(), 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# --- AI states ------------------------------------------------------------------

func _idle(delta: float) -> void:
	floor_snap_length = 0.25
	_wander_timer -= delta
	if _wander_timer <= 0.0:
		_wander_timer = randf_range(2.0, 5.0)
		_wander_target = global_position + Vector3(randf_range(-6, 6), 0, randf_range(-6, 6))
	var to := _wander_target - global_position
	to.y = 0.0
	var wish := to.normalized() if to.length() > 0.8 else Vector3.ZERO
	_move_ground(wish, 1.6, delta)
	_face(wish, delta)
	if player and not player.dead:
		var d := global_position.distance_to(player.global_position)
		if d < 13.0 or (kind != Kind.THUG) or Progress.heat >= 1.5:
			_aggro()


func _combat(delta: float) -> void:
	floor_snap_length = 0.25
	rig.tumbling = false
	if player == null or player.dead:
		rig.aiming = false
		_move_ground(Vector3.ZERO, 0.0, delta)
		return
	_attack_cd -= delta
	var to := player.global_position - global_position
	var flat := Vector3(to.x, 0, to.z)
	var d := flat.length()
	var dir := flat / maxf(d, 0.001)
	match kind:
		Kind.THUG:
			_thug(delta, d, dir)
		Kind.COP:
			_cop(delta, d, dir)
		Kind.ESPER:
			_esper(delta, d, dir)


func _thug(delta: float, d: float, dir: Vector3) -> void:
	_face(dir, delta)
	if _windup >= 0.0:
		_windup -= delta
		_move_ground(Vector3.ZERO, 0.0, delta)
		if _windup < 0.0 and d < 2.3 and absf(player.global_position.y - global_position.y) < 2.0:
			player.take_hit(9.0 * dmg_mult, dir * 7.0 + Vector3.UP * 2.5)
			Sfx.play(&"hit", 0.0, 0.8)
		return
	if d > 1.7:
		var spd := speed * (1.0 if d > 5.0 else 0.8)
		_move_ground(dir, spd, delta)
	else:
		_move_ground(Vector3.ZERO, 0.0, delta)
		if _attack_cd <= 0.0:
			_windup = 0.32
			_attack_cd = randf_range(1.0, 1.5) * rate_mult
			rig.play(&"punch", 0.6)


func _strafe_move(delta: float, d: float, dir: Vector3, near: float, far: float) -> void:
	_strafe_timer -= delta
	if _strafe_timer <= 0.0:
		_strafe_timer = randf_range(1.2, 3.0)
		_strafe_dir *= -1.0
	var wish := Vector3.ZERO
	if d > far:
		wish = dir
	elif d < near:
		wish = -dir
	var side := dir.cross(Vector3.UP) * _strafe_dir * 0.7
	_move_ground((wish + side).normalized(), speed * (1.0 if d > far else 0.6), delta)


func _cop(delta: float, d: float, dir: Vector3) -> void:
	_face(dir, delta)
	rig.aiming = d < 32.0
	if _windup >= 0.0:
		_windup -= delta
		_move_ground(Vector3.ZERO, 0.0, delta)
		if _windup < 0.0:
			_fire_bullet()
		return
	_strafe_move(delta, d, dir, 8.0, 16.0)
	if _attack_cd <= 0.0 and d < 34.0 and _has_los():
		_windup = 0.35
		_attack_cd = randf_range(1.0, 1.8) * rate_mult


func _fire_bullet() -> void:
	var origin := rig.hand_r.global_position
	var target := player.chest() + player.velocity * 0.1
	var spread := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.045
	var dir := ((target - origin).normalized() + spread).normalized()
	Projectile.spawn(get_parent(), origin, dir * 48.0, 6.0 * dmg_mult, Projectile.Kind.BULLET, true, 1.5)
	rig.play(&"shoot", 0.3)
	Sfx.play(&"shot", -6.0)
	Fx.burst(origin + dir * 0.2, Color(1.0, 0.85, 0.4), 4, 4.0, 0.05, 0.12, dir, 25.0, 0.0)


func _esper(delta: float, d: float, dir: Vector3) -> void:
	_face(dir, delta)
	_dash_cd -= delta
	_shove_cd -= delta
	if _windup >= 0.0:
		_windup -= delta
		_move_ground(Vector3.ZERO, 0.0, delta)
		rig.set_glow(ESPER_COLOR, 1.5 * (1.0 - _windup / 0.5))
		if _windup < 0.0:
			rig.set_glow(Color.BLACK, 0.0)
			var origin := rig.hand_r.global_position
			var aim := ((player.chest() - origin).normalized())
			Projectile.spawn(get_parent(), origin, aim * 24.0, 14.0 * dmg_mult, Projectile.Kind.BOLT, true, 11.0)
			Sfx.play(&"bolt", -2.0)
		return
	if d < 5.0 and _shove_cd <= 0.0:
		_shove_cd = 3.5
		rig.play(&"cast", 0.5)
		player.take_hit(8.0 * dmg_mult, dir * 17.0 + Vector3.UP * 7.0)
		Fx.ring(tk_center(), 5.0, ESPER_COLOR, 0.4, dir)
		Fx.sphere_flash(tk_center() + dir, 1.2, ESPER_COLOR, 0.25)
		Sfx.play(&"push", -3.0, 1.4)
		return
	if _dash_cd <= 0.0:
		_dash_cd = randf_range(2.5, 4.5)
		var side := dir.cross(Vector3.UP) * (1.0 if randf() > 0.5 else -1.0)
		velocity += side * 18.0
		Fx.burst(tk_center(), ESPER_COLOR, 14, 5.0, 0.12, 0.5)
		Sfx.play(&"whoosh", -6.0, 1.5)
	_strafe_move(delta, d, dir, 9.0, 18.0)
	if _attack_cd <= 0.0 and d < 40.0 and _has_los():
		_windup = 0.5
		_attack_cd = randf_range(1.8, 2.6) * rate_mult
		rig.play(&"cast", 0.8)


# --- telekinesis-driven states ---------------------------------------------------

func _ballistic(delta: float) -> void:
	var pre := velocity
	velocity.y -= GRAVITY * delta
	if is_on_floor():
		var f := exp(-(6.0 if dead else 3.0) * delta)
		velocity.x *= f
		velocity.z *= f
	move_and_slide()

	for i in get_slide_collision_count():
		var col := get_slide_collision(i)
		var n := col.get_normal()
		var into := -pre.dot(n)
		if into > 11.0 and _impact_cd <= 0.0:
			_impact_cd = 0.35
			var pos := col.get_position()
			if n.y < 0.6:
				var dmg := (into - 8.0) * 2.4
				Fx.dust(pos, 10, 5.0)
				Fx.shake(clampf(into / 60.0, 0.1, 0.35))
				Sfx.play(&"hit", 0.0, 0.7)
				velocity += n * into * 0.35
				if not dead:
					take_damage(dmg, &"wall")
					if into > 17.0:
						Progress.register_combo("WALL SPLAT", 20)
			elif into > 15.0:
				Fx.dust(pos, 14, 6.0)
				Sfx.play(&"hit", -2.0, 0.6)
				if not dead:
					take_damage((into - 12.0) * 1.8, &"ground")
					if into > 22.0:
						Progress.register_combo("FACEPLANT", 15)

	if pre.length() > 9.0 and _bowl_cd <= 0.0:
		for e in get_tree().get_nodes_in_group(&"enemies"):
			var other := e as Enemy
			if other == self or other._bowl_cd > 0.0:
				continue
			if other.tk_center().distance_to(tk_center()) < 1.4:
				_bowl_cd = 0.4
				other._bowl_cd = 0.4
				var was_alive := not other.dead
				other.tk_push(pre * 0.75 + Vector3.UP * 4.0, pre.length() * 1.3 * Progress.power_mult(), &"bowl")
				velocity *= 0.5
				if not dead:
					take_damage(pre.length() * 0.6, &"bowl")
				if was_alive:
					Progress.register_combo("HUMAN BOWLING", 25)
				Fx.shake(0.25)

	if is_on_floor() and velocity.length() < 2.5 and _state_time > 0.4:
		rig.tumbling = false
		_thrown = false
		if not dead:
			if _state_time > 0.9:
				_set_state(State.COMBAT)
		else:
			velocity = Vector3.ZERO


func _held(delta: float) -> void:
	var to := _hold_target - global_position
	var v := to * 14.0
	if v.length() > 45.0:
		v = v.normalized() * 45.0
	velocity = v
	move_and_slide()
	_face(player.global_position - global_position if player else Vector3.FORWARD, delta)


func _lifted(delta: float) -> void:
	_lift_time -= delta
	var t := 1.0 - exp(-5.0 * delta)
	velocity.x = lerpf(velocity.x, 0.0, t)
	velocity.z = lerpf(velocity.z, 0.0, t)
	velocity.y = (_lift_target_y - global_position.y) * 4.0 + sin(_state_time * 3.0) * 0.6
	move_and_slide()
	if _lift_time <= 0.0:
		rig.set_glow(Color.BLACK, 0.0)
		_launch(Vector3(0, -2.0, 0))
