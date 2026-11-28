class_name Player
extends CharacterBody3D
## Third-person telekinetic. Movement and health here; powers live in the Powers child.

signal health_changed(hp: float, max_hp: float)
signal died
signal dodged(perfect: bool)

## Default ground speed (no separate sprint; Shift is dodge).
const RUN := 11.0
const JUMP_V := 9.0
const GRAVITY := 24.0
const FLY_SPEED := 15.0
const FLY_BOOST := 36.0
const DASH_SPEED := 24.0
const DASH_TIME := 0.2
const BLINK_DIST := 7.5
const IFRAMES := 0.35
const DODGE_STRAIN := 8.0
## A threat landing this soon after the dodge starts (or a hit absorbed this early) is a perfect dodge.
const PERFECT_WINDOW := 0.18
const DOUBLE_TAP := 0.25
const TAP_DIRS: Dictionary[StringName, Vector2] = {
	&"move_forward": Vector2(0, -1), &"move_back": Vector2(0, 1),
	&"move_left": Vector2(-1, 0), &"move_right": Vector2(1, 0),
}

var max_hp := 100.0
var hp := 100.0
var flying := false
var dead := false
var rig: CharacterRig
var cam: CameraRig
var powers: Powers

var _regen_delay := 0.0
var _stun := 0.0
var _last_air_jump := -10.0
var _time := 0.0
var burn_time := 0.0
var chill := 0.0
var stun_time := 0.0
var _burn_tick := 0.0
var _status_fx: CPUParticles3D

var invuln := 0.0
var _dash_t := 0.0
var _dash_dir := Vector3.ZERO
var _dodge_age := 10.0
var _perfect_done := true
var _ghost_t := 0.0
var _tap_time: Dictionary[StringName, float] = {}
var _zones: Array[ZoneThreat] = []
var _shape: CapsuleShape3D


class ZoneThreat:
	var pos: Vector3
	var radius: float
	var lands: float

	func _init(p: Vector3, r: float, at: float) -> void:
		pos = p
		radius = r
		lands = at


func _ready() -> void:
	add_to_group(&"player")
	collision_layer = 2
	collision_mask = 1 | 4 | 8
	floor_snap_length = 0.3
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	shape.shape = cap
	shape.position = Vector3(0, 0.9, 0)
	add_child(shape)
	_shape = cap

	rig = CharacterRig.new()
	rig.character = &"player"
	var theme := Progress.theme_color()
	rig.glow_color = Color(theme.r, theme.g, theme.b, 1.0)
	add_child(rig)

	cam = CameraRig.new()
	cam.target = self
	add_child(cam)

	powers = Kinesis.create_powers(Progress.kinesis)
	powers.player = self
	add_child(powers)

	_status_fx = CPUParticles3D.new()
	_status_fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_status_fx.amount = 24
	_status_fx.lifetime = 0.5
	_status_fx.local_coords = false
	_status_fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_status_fx.emission_box_extents = Vector3(0.3, 0.8, 0.3)
	_status_fx.position = Vector3(0, 1.0, 0)
	var sm := Fx.low_sphere(0.07, 8)
	_status_fx.mesh = sm
	var smat := Fx.additive(Color.WHITE, 1.0)
	smat.vertex_color_use_as_albedo = true
	_status_fx.material_override = smat
	_status_fx.gravity = Vector3(0, 3.0, 0)
	_status_fx.emitting = false
	add_child(_status_fx)


func apply_burn(duration: float) -> void:
	if dead or invuln > 0.0:
		return
	burn_time = maxf(burn_time, duration)


func apply_chill(amount: float) -> void:
	if dead or invuln > 0.0:
		return
	chill = clampf(chill + amount, 0.0, 1.0)


func apply_stun(duration: float) -> void:
	if dead or invuln > 0.0:
		return
	stun_time = maxf(stun_time, duration)
	rig.flash(Color(1, 0.95, 0.4), 2.0)


func move_scale() -> float:
	return 1.0 - 0.55 * chill


func _tick_status(delta: float) -> void:
	chill = maxf(chill - 0.3 * delta, 0.0)
	stun_time = maxf(stun_time - delta, 0.0)
	if burn_time > 0.0:
		burn_time -= delta
		_burn_tick -= delta
		if _burn_tick <= 0.0:
			_burn_tick = 0.5
			take_hit(2.5)
	var active := burn_time > 0.0 or chill > 0.25 or stun_time > 0.0
	_status_fx.emitting = active
	if active:
		var c := Projectile.FIRE_COLOR
		if stun_time > 0.0:
			c = Color(1, 0.95, 0.4)
		elif chill > 0.25 and burn_time <= 0.0:
			c = Projectile.ICE_COLOR
		_status_fx.color = Color(c.r * 2.0, c.g * 2.0, c.b * 2.0)


func chest() -> Vector3:
	return global_position + Vector3(0, 1.3, 0)


## World point under the crosshair (or far along the view ray).
func aim_point(max_dist: float = 250.0) -> Vector3:
	var from := cam.camera.global_position
	var to := from + cam.forward() * max_dist
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 4 | 8)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return to
	var p: Vector3 = hit["position"]
	return p


## Aim direction for powers fired from `origin`. Snaps to the soft/hard lock target when there is one,
## leading it by flight time if `lead_speed` (m/s) is given.
func aim_dir_from(origin: Vector3, lead_speed: float = 0.0) -> Vector3:
	var target := powers.aim_target()
	if target:
		var p := target.tk_center()
		if lead_speed > 0.0:
			p += target.velocity * (origin.distance_to(p) / lead_speed)
		var td := p - origin
		if td.length() > 1.0:
			return td.normalized()
	var d := aim_point() - origin
	if d.length() < 2.0:
		return cam.forward()
	return d.normalized()


func toggle_flight() -> void:
	flying = not flying
	if flying:
		velocity.y = maxf(velocity.y, 6.0)
		Fx.ring(global_position + Vector3.UP * 0.1, 3.5, Progress.theme_color(), 0.4)
		Fx.dust(global_position, 14, 6.0)
		Sfx.play(&"whoosh", -2.0, 0.8)


func _physics_process(delta: float) -> void:
	_time += delta
	if dead:
		velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)
		velocity.y -= GRAVITY * delta
		move_and_slide()
		return

	_stun = maxf(_stun - delta, 0.0)
	invuln = maxf(invuln - delta, 0.0)
	_dodge_age += delta
	_tick_status(delta)
	_regen_delay -= delta
	if _regen_delay <= 0.0 and hp < max_hp:
		hp = minf(hp + 9.0 * delta, max_hp)
		health_changed.emit(hp, max_hp)

	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var input := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	if not captured or stun_time > 0.0:
		input = Vector2.ZERO
	var yaw_basis := Basis(Vector3.UP, cam.yaw)
	var wish := yaw_basis * Vector3(input.x, 0.0, input.y)
	if captured:
		_read_dodge_input(input)

	if powers.slamming:
		pass
	elif _dash_t > 0.0:
		_dash(delta)
	elif flying:
		_fly(delta, input)
	else:
		_ground(delta, wish)
	move_and_slide()

	if flying and is_on_floor() and Input.is_action_pressed(&"descend"):
		flying = false
	_update_rig(delta, wish)


func _ground(delta: float, wish: Vector3) -> void:
	var target_v := wish * RUN * move_scale()
	var control := 14.0 if is_on_floor() else 4.0
	if _stun > 0.0:
		control = 1.0
	var t := 1.0 - exp(-control * delta)
	velocity.x = lerpf(velocity.x, target_v.x, t)
	velocity.z = lerpf(velocity.z, target_v.z, t)
	cam.fov_extra = lerpf(cam.fov_extra, 0.0, 1.0 - exp(-6.0 * delta))
	if is_on_floor():
		if Input.is_action_just_pressed(&"jump") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			velocity.y = JUMP_V
			_last_air_jump = _time
	else:
		velocity.y -= GRAVITY * delta
		if Input.is_action_just_pressed(&"jump") and Progress.is_unlocked(&"fly") and powers.has_flight():
			if _time - _last_air_jump < 0.4 or velocity.y < 0.0:
				toggle_flight()
			_last_air_jump = _time


func _fly(delta: float, input: Vector2) -> void:
	var view := cam.camera.global_basis
	var fwd := -view.z
	var right := view.x
	var dir := fwd * -input.y + right * input.x
	var vertical := 0.0
	if Input.is_action_pressed(&"jump"):
		vertical += 1.0
	if Input.is_action_pressed(&"descend"):
		vertical -= 1.0
	dir += Vector3.UP * vertical
	# Shift taps blink (dodge); keep holding it to boost.
	var boosting := Input.is_action_pressed(&"dodge")
	var speed := (FLY_BOOST if boosting else FLY_SPEED) * move_scale()
	var target_v := Vector3.ZERO
	if dir.length() > 0.05:
		target_v = dir.normalized() * speed
	else:
		target_v.y = sin(_time * 2.0) * 0.4
	var t := 1.0 - exp(-(3.0 if boosting else 5.0) * delta)
	velocity = velocity.lerp(target_v, t)
	cam.fov_extra = lerpf(cam.fov_extra, 18.0 if boosting and dir.length() > 0.05 else 4.0, 1.0 - exp(-4.0 * delta))


func _update_rig(delta: float, wish: Vector3) -> void:
	var horizontal := Vector2(velocity.x, velocity.z)
	rig.move_speed = horizontal.length()
	rig.airborne = not is_on_floor() and not flying
	rig.flying = flying
	rig.fly_ratio = clampf(velocity.length() / FLY_BOOST, 0.0, 1.0)

	var face_yaw := rig.rotation.y
	rig.dodging = _dash_t > 0.0
	if _dash_t > 0.0:
		face_yaw = atan2(-_dash_dir.x, -_dash_dir.z)
	elif powers.wants_aim_facing():
		face_yaw = cam.yaw
	elif flying and velocity.length() > 2.0:
		face_yaw = atan2(-velocity.x, -velocity.z)
	elif wish.length() > 0.1:
		face_yaw = atan2(-wish.x, -wish.z)
	rig.rotation.y = lerp_angle(rig.rotation.y, face_yaw, 1.0 - exp(-14.0 * delta))


# --- dodge ------------------------------------------------------------------------

func is_dodging() -> bool:
	return _dash_t > 0.0 or invuln > 0.0


## Dodge key dodges toward the held direction; double-tapping a direction dodges that way.
func _read_dodge_input(input: Vector2) -> void:
	if Input.is_action_just_pressed(&"dodge"):
		dodge(input)
		return
	for action: StringName in TAP_DIRS:
		if not Input.is_action_just_pressed(action):
			continue
		if _time - _tap_time.get(action, -10.0) < DOUBLE_TAP:
			_tap_time[action] = -10.0
			dodge(TAP_DIRS[action])
		else:
			_tap_time[action] = _time


## `input` is a move-stick vector (x right, y back). Zero dodges backwards.
## Ground: short dash. Airborne or flying: short blink. Returns true if it fired.
func dodge(input: Vector2) -> bool:
	if dead or stun_time > 0.0 or powers.slamming or powers.cooldowns[&"dodge"] > 0.0:
		return false
	if input.length() < 0.2:
		input = Vector2(0, 1)
	input = input.normalized()
	powers.cooldowns[&"dodge"] = powers.cooldown_max[&"dodge"]
	if not powers.overloaded:
		powers.add_strain(DODGE_STRAIN)
	_dodge_age = 0.0
	_perfect_done = false
	invuln = IFRAMES
	_stun = 0.0
	var col := Progress.theme_color()
	Fx.afterimage(rig, col, 0.4, 0.55)
	if flying or not is_on_floor():
		_blink(input, col)
	else:
		_dash_dir = Basis(Vector3.UP, cam.yaw) * Vector3(input.x, 0.0, input.y)
		_dash_t = DASH_TIME
		_ghost_t = 0.06
		velocity = Vector3(_dash_dir.x * DASH_SPEED, minf(velocity.y, 0.0), _dash_dir.z * DASH_SPEED)
		Fx.dust(global_position, 10, 4.0)
		Sfx.play(&"whoosh", -3.0, 1.5)
	Fx.fov_kick(6.0)
	var perfect := _imminent_threat()
	if perfect:
		_perfect_dodge()
	dodged.emit(perfect)
	return true


func _dash(delta: float) -> void:
	_dash_t -= delta
	var k := clampf(_dash_t / DASH_TIME, 0.0, 1.0)
	var spd := lerpf(RUN, DASH_SPEED, sqrt(k))
	velocity.x = _dash_dir.x * spd
	velocity.z = _dash_dir.z * spd
	velocity.y -= GRAVITY * delta
	_ghost_t -= delta
	if _ghost_t <= 0.0 and _dash_t > 0.03:
		_ghost_t = 0.07
		Fx.afterimage(rig, Progress.theme_color(), 0.25, 0.3)


func _blink(input: Vector2, col: Color) -> void:
	var dir: Vector3
	if flying:
		var view := cam.camera.global_basis
		dir = (-view.z * -input.y + view.x * input.x).normalized()
	else:
		dir = Basis(Vector3.UP, cam.yaw) * Vector3(input.x, 0.0, input.y)
	var motion := dir * BLINK_DIST
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _shape
	q.transform = Transform3D(Basis.IDENTITY, global_position + Vector3(0, 0.9, 0))
	q.motion = motion
	q.collision_mask = 1 | 8
	q.exclude = [get_rid()]
	var frac := get_world_3d().direct_space_state.cast_motion(q)
	var safe := frac[0] if frac.size() > 0 else 1.0
	var start := chest()
	global_position += motion * safe
	if flying:
		velocity = dir * FLY_SPEED
	else:
		velocity = Vector3(dir.x * 9.0, maxf(velocity.y, 2.0), dir.z * 9.0)
	var streak := Fx.make_beam(Color(col.r, col.g, col.b, 0.6), 0.05)
	Fx.world().add_child(streak)
	Fx.place_beam(streak, start, chest())
	var smat := streak.material_override as StandardMaterial3D
	var tw := streak.create_tween()
	tw.tween_property(smat, "albedo_color:a", 0.0, 0.2)
	tw.tween_callback(streak.queue_free)
	Fx.burst(start, col, 14, 5.0, 0.08, 0.3)
	Fx.burst(chest(), col, 18, 6.0, 0.08, 0.35)
	Fx.sphere_flash(chest(), 0.6, Color(col.r, col.g, col.b, 0.5), 0.15)
	Sfx.play(&"whoosh", -2.0, 1.9)


## Boss ground strikes announce themselves here so a dodge can count as a near miss.
func register_threat(pos: Vector3, radius: float, delay: float) -> void:
	for i in range(_zones.size() - 1, -1, -1):
		if _zones[i].lands < _time:
			_zones.remove_at(i)
	_zones.append(ZoneThreat.new(pos, radius, _time + delay))


func _imminent_threat() -> bool:
	var me := chest()
	var window := PERFECT_WINDOW + 0.05
	for z in _zones:
		var eta := z.lands - _time
		var flat := Vector2(global_position.x - z.pos.x, global_position.z - z.pos.z)
		if eta >= 0.0 and eta <= window and flat.length() <= z.radius + 0.3 and absf(global_position.y - z.pos.y) < 3.5:
			return true
	for n in get_tree().get_nodes_in_group(&"projectiles"):
		var p := n as Projectile
		if p and p.threat_eta(me, 1.3) <= window:
			return true
	for n in get_tree().get_nodes_in_group(&"enemies_alive"):
		var e := n as Enemy
		if e and e.threat_eta() <= window:
			return true
	return false


func _perfect_dodge() -> void:
	if _perfect_done:
		return
	_perfect_done = true
	invuln = maxf(invuln, 0.5)
	powers.cooldowns[&"dodge"] = 0.0
	powers.strain = maxf(powers.strain - DODGE_STRAIN * 2.0, 0.0)
	var col := Progress.theme_color()
	Fx.ring(chest(), 4.0, col, 0.5, cam.forward())
	Fx.sphere_flash(chest(), 2.2, Color(col.r, col.g, col.b, 0.5), 0.3)
	Fx.fov_kick(10.0)
	Sfx.play(&"whoosh", 2.0, 0.45)
	Progress.register_combo("CLOSE CALL", 20)
	Fx.hit_stop(0.45, 0.25)


func take_hit(amount: float, knock: Vector3 = Vector3.ZERO) -> void:
	if dead:
		return
	if invuln > 0.0:
		if _dodge_age <= PERFECT_WINDOW:
			_perfect_dodge()
		return
	if powers.shield_active:
		amount *= 0.25
		knock *= 0.2
	hp -= amount
	_regen_delay = 4.0
	Progress.notify_combat()
	if knock.length() > 3.0:
		velocity += knock
		_stun = 0.3
		if flying and knock.length() > 8.0:
			flying = false
	rig.flash(Color(1.0, 0.15, 0.1), 2.5)
	Fx.shake(clampf(amount / 30.0, 0.15, 0.6))
	Sfx.play(&"hurt", -2.0)
	health_changed.emit(maxf(hp, 0.0), max_hp)
	if hp <= 0.0:
		_die()


func _die() -> void:
	dead = true
	flying = false
	powers.drop_everything()
	rig.dead = true
	Fx.shake(0.8)
	Fx.hit_stop(0.25, 0.1)
	died.emit()
