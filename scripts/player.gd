class_name Player
extends CharacterBody3D
## Third-person telekinetic. Movement and health here; powers live in the Powers child.

signal health_changed(hp: float, max_hp: float)
signal died

const WALK := 6.5
const SPRINT := 11.0
const JUMP_V := 9.0
const GRAVITY := 24.0
const FLY_SPEED := 15.0
const FLY_BOOST := 36.0

var max_hp := 100.0
var hp := 100.0
var flying := false
var dead := false
var rig: DummyRig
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

	rig = DummyRig.new()
	rig.body_color = Color(0.13, 0.14, 0.18)
	rig.limb_color = Color(0.88, 0.74, 0.32)
	rig.accent_color = Color(0.22, 0.27, 0.36)
	rig.joint_color = Color(0.08, 0.08, 0.1)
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
	if dead:
		return
	burn_time = maxf(burn_time, duration)


func apply_chill(amount: float) -> void:
	if dead:
		return
	chill = clampf(chill + amount, 0.0, 1.0)


func apply_stun(duration: float) -> void:
	if dead:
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


func aim_dir_from(origin: Vector3) -> Vector3:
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
	_tick_status(delta)
	_regen_delay -= delta
	if _regen_delay <= 0.0 and hp < max_hp:
		hp = minf(hp + 9.0 * delta, max_hp)
		health_changed.emit(hp, max_hp)

	var input := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or stun_time > 0.0:
		input = Vector2.ZERO
	var yaw_basis := Basis(Vector3.UP, cam.yaw)
	var wish := yaw_basis * Vector3(input.x, 0.0, input.y)

	if powers.slamming:
		pass
	elif flying:
		_fly(delta, input)
	else:
		_ground(delta, wish)
	move_and_slide()

	if flying and is_on_floor() and Input.is_action_pressed(&"descend"):
		flying = false
	_update_rig(delta, wish)


func _ground(delta: float, wish: Vector3) -> void:
	var sprinting := Input.is_action_pressed(&"sprint") and wish.length() > 0.1
	var target_v := wish * (SPRINT if sprinting else WALK) * move_scale()
	var control := 14.0 if is_on_floor() else 4.0
	if _stun > 0.0:
		control = 1.0
	var t := 1.0 - exp(-control * delta)
	velocity.x = lerpf(velocity.x, target_v.x, t)
	velocity.z = lerpf(velocity.z, target_v.z, t)
	cam.fov_extra = lerpf(cam.fov_extra, 8.0 if sprinting else 0.0, 1.0 - exp(-6.0 * delta))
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
	var boosting := Input.is_action_pressed(&"sprint")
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
	if powers.wants_aim_facing():
		face_yaw = cam.yaw
	elif flying and velocity.length() > 2.0:
		face_yaw = atan2(-velocity.x, -velocity.z)
	elif wish.length() > 0.1:
		face_yaw = atan2(-wish.x, -wish.z)
	rig.rotation.y = lerp_angle(rig.rotation.y, face_yaw, 1.0 - exp(-14.0 * delta))


func take_hit(amount: float, knock: Vector3 = Vector3.ZERO) -> void:
	if dead:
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
