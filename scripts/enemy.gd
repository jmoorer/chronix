class_name Enemy
extends CharacterBody3D
## Human enemy. Combat AI is a small FSM; LAUNCHED/HELD/LIFTED are power-driven states.
## Kinetic kinds (ESPER, PYRO, CRYO, ELECTRO) share one ranged/close/dash loop.
## Status effects: burn (DoT + panic), chill -> freeze, stun. Boss extends this class.

signal killed(enemy: Enemy)

enum Kind { THUG, COP, ESPER, PYRO, CRYO, ELECTRO }
enum State { IDLE, COMBAT, LAUNCHED, HELD, LIFTED }

const GRAVITY := 22.0
const ESPER_COLOR := Color(0.8, 0.35, 1.0)
const STUN_COLOR := Color(1.0, 0.95, 0.4)
const KINETIC_NAMES: Dictionary[Kind, String] = {
	Kind.ESPER: "ESPER", Kind.PYRO: "PYRO", Kind.CRYO: "CRYO", Kind.ELECTRO: "VOLT",
}
const MODELS: Dictionary[Kind, StringName] = {
	Kind.THUG: &"thug", Kind.COP: &"cop", Kind.ESPER: &"esper",
	Kind.PYRO: &"pyro", Kind.CRYO: &"cryo", Kind.ELECTRO: &"electro",
}

var kind: Kind = Kind.THUG
var state: State = State.IDLE
var hp := 60.0
var max_hp := 60.0
var dead := false
var speed := 5.0
var tier := 0
var elite := false
var boss := false
var dmg_mult := 1.0
var rate_mult := 1.0
var knock_resist := 0.0
var cc_resist := 0.0
var rig: CharacterRig
var player: Player

var burn_time := 0.0
var burn_dps := 0.0
var chill := 0.0
var frozen_time := 0.0
var stun_time := 0.0

var _attack_cd := 1.5
var _windup := -1.0
var _windup_total := 0.5
var _aim_lock := Vector3.ZERO
var _preview_t := 0.0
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
var _ragdoll_kick := false
var _thrown := false
var _wander_target := Vector3.ZERO
var _wander_timer := 0.0
var _burn_tick := 0.0
var _ice_mesh: MeshInstance3D
var _status_fx: CPUParticles3D


static func element_color(k: Kind) -> Color:
	match k:
		Kind.PYRO:
			return Projectile.FIRE_COLOR
		Kind.CRYO:
			return Projectile.ICE_COLOR
		Kind.ELECTRO:
			return STUN_COLOR
	return ESPER_COLOR


func is_kinetic() -> bool:
	return kind == Kind.ESPER or kind == Kind.PYRO or kind == Kind.CRYO or kind == Kind.ELECTRO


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

	rig = CharacterRig.new()
	rig.ragdoll_settled.connect(_on_ragdoll_settled)
	_setup_kind()
	_apply_scaling()
	hp = max_hp
	add_child(rig)
	if elite:
		rig.scale = Vector3.ONE * 1.12
		_add_tag("ELITE", Color(1.0, 0.8, 0.25), 2.35)
	_build_status_fx()
	_strafe_dir = 1.0 if randf() > 0.5 else -1.0
	_wander_target = global_position


func _setup_kind() -> void:
	rig.character = MODELS[kind]
	match kind:
		Kind.THUG:
			max_hp = 55.0
			speed = 5.8
			rig.combat_idle = true
		Kind.COP:
			max_hp = 70.0
			speed = 5.2
			rig.has_gun = true
			_attack_cd = randf_range(1.0, 2.0)
		_:
			max_hp = 150.0
			speed = 6.5
			var c := element_color(kind)
			rig.glow_color = Color(c.r, c.g, c.b, 1.0)
			rig.hover = true
			_attack_cd = 2.5


func _add_tag(text: String, col: Color, height: float) -> Label3D:
	var tag := Label3D.new()
	tag.text = text
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font_size = 40
	tag.outline_size = 10
	tag.modulate = col
	tag.pixel_size = 0.006
	tag.position = Vector3(0, height, 0)
	add_child(tag)
	return tag


func _build_status_fx() -> void:
	_status_fx = CPUParticles3D.new()
	_status_fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_status_fx.amount = 20
	_status_fx.lifetime = 0.5
	_status_fx.local_coords = false
	_status_fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_status_fx.emission_box_extents = Vector3(0.3, 0.8, 0.3) * rig.scale.x
	_status_fx.position = Vector3(0, 1.0 * rig.scale.y, 0)
	var sm := Fx.low_sphere(0.08, 8)
	_status_fx.mesh = sm
	var smat := Fx.additive(Color.WHITE, 1.0)
	smat.vertex_color_use_as_albedo = true
	_status_fx.material_override = smat
	_status_fx.gravity = Vector3(0, 3.5, 0)
	_status_fx.emitting = false
	add_child(_status_fx)


## Enemies are rolled against the player's level when they spawn.
func _apply_scaling() -> void:
	tier = Progress.level - 1
	elite = not boss and randf() < minf(0.07 * tier, 0.45)
	var hp_mult := 1.0 + 0.2 * tier
	dmg_mult = 1.0 + 0.12 * tier
	rate_mult = maxf(1.0 - 0.04 * tier, 0.65)
	speed *= 1.0 + minf(0.025 * tier, 0.2)
	if elite:
		hp_mult *= 1.7
		dmg_mult *= 1.3
		rate_mult *= 0.85
		speed *= 1.08
		if is_kinetic():
			var c := element_color(kind).lightened(0.4)
			rig.glow_color = Color(c.r, c.g, c.b, 1.0)
		else:
			rig.glow_color = Color(1.0, 0.75, 0.2, 1.0)
	max_hp *= hp_mult


func _xp(base: float) -> int:
	return int(base * (1.0 + 0.1 * tier) * (2.0 if elite else 1.0))


# --- status effects ----------------------------------------------------------------

func apply_burn(duration: float, dps: float) -> void:
	if dead:
		return
	if frozen_time > 0.0:
		_unfreeze()
		return
	burn_time = maxf(burn_time, duration * (1.0 - cc_resist * 0.5))
	burn_dps = maxf(burn_dps, dps)
	chill = 0.0


func apply_chill(amount: float) -> void:
	if dead or frozen_time > 0.0:
		return
	burn_time = 0.0
	chill += amount * (1.0 - cc_resist)
	if chill >= 1.0:
		freeze(2.8)


func freeze(duration: float) -> void:
	if dead:
		return
	frozen_time = duration * (1.0 - cc_resist * 0.65)
	chill = 0.0
	burn_time = 0.0
	_windup = -1.0
	rig.frozen = true
	rig.aiming = false
	if _ice_mesh == null:
		_ice_mesh = MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(1.0, 2.1, 1.0) * rig.scale.x
		_ice_mesh.mesh = b
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.7, 0.92, 1.0, 0.45)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = 0.05
		m.metallic = 0.3
		m.emission_enabled = true
		m.emission = Color(0.5, 0.8, 1.0)
		m.emission_energy_multiplier = 0.3
		_ice_mesh.material_override = m
		_ice_mesh.position = Vector3(0, 1.05 * rig.scale.y, 0)
		add_child(_ice_mesh)
	_ice_mesh.visible = true
	_ice_mesh.rotation = Vector3(randf_range(-0.1, 0.1), randf() * TAU, randf_range(-0.1, 0.1))
	Sfx.play(&"catch", -4.0, 0.5)
	Fx.burst(tk_center(), Projectile.ICE_COLOR, 12, 4.0, 0.1, 0.4)


func _unfreeze() -> void:
	frozen_time = 0.0
	rig.frozen = false
	if _ice_mesh:
		_ice_mesh.visible = false


func apply_stun(duration: float) -> void:
	if dead:
		return
	stun_time = maxf(stun_time, duration * (1.0 - cc_resist * 0.7))
	_windup = -1.0
	rig.aiming = false


func is_frozen() -> bool:
	return frozen_time > 0.0


func is_stunned() -> bool:
	return stun_time > 0.0


func is_burning() -> bool:
	return burn_time > 0.0


## Seconds until this enemy's current wind-up lands on the player (INF if it won't).
## Used by the player's perfect-dodge check; ranged casts are covered by their projectiles.
func threat_eta() -> float:
	if dead or state != State.COMBAT or _windup < 0.0 or not is_instance_valid(player):
		return INF
	var to := player.global_position - global_position
	match kind:
		Kind.THUG:
			if Vector2(to.x, to.z).length() < 2.6 and absf(to.y) < 2.0:
				return _windup
		Kind.ELECTRO:
			var origin := rig.hand_r.global_position
			var end := origin + (_aim_lock - origin).normalized() * 45.0
			var cp := Geometry3D.get_closest_point_to_segment(player.chest(), origin, end)
			if cp.distance_to(player.chest()) < 1.4:
				return _windup
	return INF


func _incapacitated() -> bool:
	return frozen_time > 0.0 or stun_time > 0.0


func _tick_status(delta: float) -> void:
	chill = maxf(chill - 0.22 * delta, 0.0)
	if stun_time > 0.0:
		stun_time -= delta
		rig.struggle = stun_time > 0.0 and state == State.COMBAT
	if frozen_time > 0.0:
		frozen_time -= delta
		if frozen_time <= 0.0:
			_unfreeze()
			Fx.burst(tk_center(), Projectile.ICE_COLOR, 10, 3.0, 0.12, 0.5)
	if burn_time > 0.0:
		burn_time -= delta
		_burn_tick -= delta
		if _burn_tick <= 0.0:
			_burn_tick = 0.5
			_quiet_damage(burn_dps * 0.5, Projectile.FIRE_COLOR)
	var c := Color.BLACK
	if burn_time > 0.0:
		c = Projectile.FIRE_COLOR
	elif stun_time > 0.0:
		c = STUN_COLOR
	elif chill > 0.3:
		c = Projectile.ICE_COLOR
	_status_fx.emitting = c != Color.BLACK and not dead
	_status_fx.color = Color(c.r * 2.0, c.g * 2.0, c.b * 2.0)
	if burn_time > 0.0:
		_status_fx.gravity = Vector3(0, 5.0, 0)
	else:
		_status_fx.gravity = Vector3(0, 1.0, 0)


## Silent damage for continuous effects (beams); no numbers or sounds.
func drain(dmg: float) -> void:
	if dead:
		return
	hp -= dmg
	if hp <= 0.0:
		_die()


func _quiet_damage(dmg: float, col: Color) -> void:
	if dead:
		return
	hp -= dmg
	Fx.damage_number(tk_center() + Vector3.UP * 0.6, dmg, col, false)
	if hp <= 0.0:
		_die()


# --- power interface (shared with Prop) -------------------------------------------

func tk_center() -> Vector3:
	return global_position + Vector3(0, 1.0 * rig.scale.y, 0)


func tk_airborne() -> bool:
	return state == State.LAUNCHED or state == State.LIFTED or state == State.HELD or not is_on_floor()


func tk_can_grab() -> bool:
	return not boss


func tk_hold_distance() -> float:
	return 3.6


func tk_grab() -> void:
	rig.end_ragdoll()
	_hold_target = global_position
	_set_state(State.HELD)
	_thrown = false
	rig.struggle = not dead and not is_frozen()
	rig.tumbling = false
	rig.set_glow(Progress.theme_color(), 0.3)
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
	if boss:
		velocity += Vector3(vel.x, 0, vel.z) * (1.0 - knock_resist)
		return true
	if not dead or vel.length() > 0.1:
		_launch(vel)
	return true


func tk_lift(height: float, duration: float) -> bool:
	if state == State.HELD or boss:
		return false
	rig.end_ragdoll()
	_set_state(State.LIFTED)
	_lift_target_y = global_position.y + height
	_lift_time = duration
	rig.struggle = not dead and not is_frozen()
	rig.tumbling = false
	rig.set_glow(Progress.theme_color(), 0.25)
	floor_snap_length = 0.0
	_aggro()
	return not dead


func take_damage(dmg: float, source: StringName = &"") -> void:
	if dead or dmg <= 0.0:
		return
	if frozen_time > 0.0 and dmg >= 18.0 and source != &"chill":
		var bonus := 35.0 * Progress.power_mult() * (0.5 if boss else 1.0)
		dmg += bonus
		_unfreeze()
		Fx.burst(tk_center(), Projectile.ICE_COLOR, 30, 9.0, 0.2, 0.7, Vector3.UP, 180.0, -18.0)
		Fx.sphere_flash(tk_center(), 1.8, Projectile.ICE_COLOR, 0.25)
		Sfx.play(&"explode", -6.0, 1.8)
		Progress.register_combo("SHATTER", 25)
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
	_on_damaged()
	if hp <= 0.0:
		_die()
	elif (state == State.COMBAT or state == State.IDLE) and not is_frozen():
		rig.play(&"hurt", 0.3)


func _on_damaged() -> void:
	pass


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
	state = State.LAUNCHED
	_state_time = 0.0
	_windup = -1.0
	rig.aiming = false
	rig.struggle = false
	velocity = vel
	floor_snap_length = 0.0
	if dead:
		_ragdoll_kick = true
	if vel.length() > 4.0 and not is_frozen():
		rig.start_tumble()
	if not _thrown:
		rig.set_glow(Color.BLACK, 0.0)


func _die() -> void:
	dead = true
	hp = 0.0
	remove_from_group(&"enemies_alive")
	collision_layer = 16
	collision_mask = 1
	_unfreeze()
	burn_time = 0.0
	stun_time = 0.0
	_status_fx.emitting = false
	rig.dead = true
	rig.struggle = false
	rig.aiming = false
	rig.hover = false
	_ragdoll_kick = true
	Progress.kills += 1
	match kind:
		Kind.THUG:
			Progress.add_xp(_xp(22))
			Progress.add_heat(0.3)
		Kind.COP:
			Progress.add_xp(_xp(30))
			Progress.add_heat(0.55)
		_:
			Progress.add_xp(_xp(60))
			Progress.add_heat(0.8)
			if not boss:
				Progress.register_combo("%s DOWN" % KINETIC_NAMES[kind], 50)
			Fx.sphere_flash(tk_center(), 3.0, element_color(kind), 0.5)
	if elite:
		Progress.register_combo("ELITE TAKEDOWN", 20)
	Fx.burst(tk_center(), Color(1, 1, 1), 16, 7.0, 0.1, 0.5)
	if state == State.COMBAT or state == State.IDLE:
		state = State.LAUNCHED
		velocity += Vector3.UP * 2.0
	_on_died()
	killed.emit(self)


func _on_died() -> void:
	pass


func _on_ragdoll_settled(hips: Vector3) -> void:
	var q := PhysicsRayQueryParameters3D.create(hips + Vector3.UP * 0.5, hips + Vector3.DOWN * 5.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	global_position = hit.position if hit else hips
	velocity = Vector3.ZERO


func _physics_process(delta: float) -> void:
	_state_time += delta
	_impact_cd -= delta
	_bowl_cd -= delta
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group(&"player") as Player
	if not dead:
		_tick_status(delta)
	if _ragdoll_kick:
		_ragdoll_kick = false
		if state == State.LAUNCHED and not boss:
			rig.ragdoll(velocity)
	if rig.ragdolling:
		global_position = rig.ragdoll_hips() - Vector3(0, 1.0 * rig.scale.y, 0)
		velocity = Vector3.ZERO
		_dead_time += delta
		return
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
		if _dead_time > 15.0:
			queue_free()


# --- movement helpers -----------------------------------------------------------

func _chill_scale() -> float:
	return 1.0 - 0.6 * chill


func _move_ground(wish: Vector3, spd: float, delta: float) -> void:
	if _unstick_time > 0.0:
		_unstick_time -= delta
		wish = (wish + wish.cross(Vector3.UP) * _strafe_dir * 2.0).normalized()
	var tv := wish * spd * _chill_scale()
	var t := 1.0 - exp(-10.0 * delta)
	velocity.x = lerpf(velocity.x, tv.x, t)
	velocity.z = lerpf(velocity.z, tv.z, t)
	if is_on_floor():
		velocity.y = -1.0
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	var actual := Vector2(get_real_velocity().x, get_real_velocity().z).length()
	if wish.length() > 0.1 and actual < spd * 0.25 * _chill_scale():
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
	if _incapacitated():
		_move_ground(Vector3.ZERO, 0.0, delta)
		return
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
	if _incapacitated():
		_move_ground(Vector3.ZERO, 0.0, delta)
		return
	_attack_cd -= delta
	var to := player.global_position - global_position
	var flat := Vector3(to.x, 0, to.z)
	var d := flat.length()
	var dir := flat / maxf(d, 0.001)
	if burn_time > 0.0 and not boss and not is_kinetic():
		_panic(delta, dir)
		return
	rig.struggle = false
	_combat_kind(delta, d, dir)


func _combat_kind(delta: float, d: float, dir: Vector3) -> void:
	match kind:
		Kind.THUG:
			_thug(delta, d, dir)
		Kind.COP:
			_cop(delta, d, dir)
		_:
			_kinetic(delta, d, dir)


func _panic(delta: float, dir: Vector3) -> void:
	rig.aiming = false
	rig.struggle = true
	_windup = -1.0
	var wish := (-dir + dir.cross(Vector3.UP) * sin(_state_time * 3.0)).normalized()
	_move_ground(wish, speed * 1.1, delta)
	_face(wish, delta)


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


func _fire_bullet(spread_amt: float = 0.045, dmg: float = 6.0) -> void:
	var origin := rig.hand_r.global_position
	var target := player.chest() + player.velocity * 0.1
	var spread := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * spread_amt
	var dir := ((target - origin).normalized() + spread).normalized()
	var p := Projectile.spawn(get_parent(), origin, dir * 48.0, dmg * dmg_mult, Projectile.Kind.BULLET, true, 1.5)
	p.shooter = self
	rig.play(&"shoot", 0.3)
	Sfx.play(&"shot", -6.0)
	Fx.burst(origin + dir * 0.2, Color(1.0, 0.85, 0.4), 4, 4.0, 0.05, 0.12, dir, 25.0, 0.0)


# --- kinetic enemies --------------------------------------------------------------

func _kinetic_windup() -> float:
	match kind:
		Kind.ELECTRO:
			return 0.7
		Kind.CRYO:
			return 0.4
	return 0.5


func _kinetic(delta: float, d: float, dir: Vector3) -> void:
	_face(dir, delta)
	_dash_cd -= delta
	_shove_cd -= delta
	var col := element_color(kind)
	if _windup >= 0.0:
		_windup -= delta
		_move_ground(Vector3.ZERO, 0.0, delta)
		rig.set_glow(col, 1.5 * (1.0 - _windup / _windup_total))
		if kind == Kind.ELECTRO:
			_preview_t -= delta
			if _preview_t <= 0.0:
				_preview_t = 0.1
				Fx.lightning(rig.hand_r.global_position, _aim_lock, Color(col.r, col.g, col.b, 0.35), 0.02, 0.15, 0.09)
		if _windup < 0.0:
			rig.set_glow(Color.BLACK, 0.0)
			_kinetic_fire()
		return
	if d < 5.0 and _shove_cd <= 0.0:
		_shove_cd = 3.5
		rig.play(&"cast", 0.5)
		_kinetic_close(dir)
		return
	if _dash_cd <= 0.0:
		_dash_cd = randf_range(2.5, 4.5)
		var side := dir.cross(Vector3.UP) * (1.0 if randf() > 0.5 else -1.0)
		velocity += side * 18.0
		Fx.burst(tk_center(), col, 14, 5.0, 0.12, 0.5)
		Sfx.play(&"whoosh", -6.0, 1.5)
	_strafe_move(delta, d, dir, 9.0, 18.0)
	if _attack_cd <= 0.0 and d < 40.0 and _has_los():
		_windup_total = _kinetic_windup()
		_windup = _windup_total
		_aim_lock = player.chest() + player.velocity * 0.15
		_attack_cd = randf_range(1.8, 2.6) * rate_mult
		rig.play(&"cast", _windup_total + 0.3)


func _kinetic_fire() -> void:
	var origin := rig.hand_r.global_position
	var aim := (player.chest() - origin).normalized()
	match kind:
		Kind.ESPER:
			var p := Projectile.spawn(get_parent(), origin, aim * 24.0, 14.0 * dmg_mult, Projectile.Kind.BOLT, true, 11.0)
			p.shooter = self
			Sfx.play(&"bolt", -2.0)
		Kind.PYRO:
			var p := Projectile.spawn(get_parent(), origin, aim * 22.0, 12.0 * dmg_mult, Projectile.Kind.FIRE, true, 7.0)
			p.shooter = self
			Sfx.play(&"whoosh", -2.0, 0.6)
		Kind.CRYO:
			for i in 3:
				var spread := aim.cross(Vector3.UP).normalized() * (i - 1) * 0.07
				var p := Projectile.spawn(get_parent(), origin, (aim + spread).normalized() * 34.0, 5.0 * dmg_mult, Projectile.Kind.ICE, true, 1.0)
				p.shooter = self
			Sfx.play(&"catch", -4.0, 1.4)
		Kind.ELECTRO:
			_electro_strike(origin, _aim_lock, 15.0 * dmg_mult, 0.5)


## Hitscan bolt along a locked line; dodgeable because the aim was locked at windup start.
func _electro_strike(origin: Vector3, target: Vector3, dmg: float, stun: float) -> void:
	var dir := (target - origin).normalized()
	var end := origin + dir * 45.0
	var q := PhysicsRayQueryParameters3D.create(origin, end, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		end = hit["position"]
	var col := element_color(Kind.ELECTRO)
	Fx.lightning(origin, end, col, 0.09, 0.5, 0.18)
	Fx.burst(end, col, 10, 6.0, 0.06, 0.25)
	Sfx.play(&"bolt", 0.0, 1.6)
	var closest := Geometry3D.get_closest_point_to_segment(player.chest(), origin, end)
	if closest.distance_to(player.chest()) < 1.1:
		player.take_hit(dmg, dir * 4.0)
		player.apply_stun(stun)


func _kinetic_close(dir: Vector3) -> void:
	var col := element_color(kind)
	Fx.ring(tk_center(), 5.0, col, 0.4, dir if kind == Kind.ESPER else Vector3.UP)
	Fx.sphere_flash(tk_center() + dir, 1.2, col, 0.25)
	match kind:
		Kind.ESPER:
			player.take_hit(8.0 * dmg_mult, dir * 17.0 + Vector3.UP * 7.0)
			Sfx.play(&"push", -3.0, 1.4)
		Kind.PYRO:
			Fx.burst(tk_center() + dir * 0.6, col, 40, 14.0, 0.18, 0.45, dir, 25.0, 3.0)
			Sfx.play(&"boom", -6.0, 1.6)
			if global_position.distance_to(player.global_position) < 6.0:
				player.take_hit(8.0 * dmg_mult, dir * 6.0)
				player.apply_burn(3.0)
		Kind.CRYO:
			Fx.burst(tk_center(), col, 30, 8.0, 0.12, 0.6, Vector3.UP, 90.0, -6.0)
			Sfx.play(&"catch", 0.0, 0.5)
			if global_position.distance_to(player.global_position) < 5.5:
				player.take_hit(8.0 * dmg_mult, dir * 3.0)
				player.apply_chill(0.7)
		Kind.ELECTRO:
			for i in 4:
				Fx.lightning(tk_center(), tk_center() + Vector3(randf_range(-4, 4), randf_range(-1, 2), randf_range(-4, 4)), col, 0.05, 0.4, 0.15)
			Sfx.play(&"bolt", 0.0, 1.2)
			if global_position.distance_to(player.global_position) < 4.5:
				player.take_hit(7.0 * dmg_mult, dir * 5.0)
				player.apply_stun(0.4)


# --- power-driven states -----------------------------------------------------------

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
			if other == self or other._bowl_cd > 0.0 or other.boss:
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
