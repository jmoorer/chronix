class_name CameraRig
extends Node3D
## Over-the-shoulder orbit camera with spring-arm collision, trauma shake and FOV kicks.

var target: CharacterBody3D
var yaw := 0.0
var pitch := -0.2
var sensitivity := 0.0024
var base_fov := 72.0
var fov_extra := 0.0
var trauma := 0.0
var shake_strength := 1.0
## Hard lock-on: when set (an Enemy or anything with tk_center), the camera keeps it framed.
var lock_target: Node3D = null
var lock_rate := 9.0

var pitch_node: Node3D
var arm: SpringArm3D
var camera: Camera3D

var _fov_kick := 0.0
var _shake_t := 0.0
var _fov_current := 72.0


func _ready() -> void:
	top_level = true
	pitch_node = Node3D.new()
	add_child(pitch_node)
	arm = SpringArm3D.new()
	arm.spring_length = 4.4
	arm.margin = 0.25
	arm.collision_mask = 1
	var probe := SphereShape3D.new()
	probe.radius = 0.25
	arm.shape = probe
	arm.position = Vector3(0.75, 0.0, 0.0)
	pitch_node.add_child(arm)
	camera = Camera3D.new()
	camera.fov = base_fov
	camera.far = 900.0
	arm.add_child(camera)
	camera.make_current()
	if target:
		arm.add_excluded_object(target.get_rid())
	Fx.camera_rig = self


func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)


func kick_fov(amount: float) -> void:
	_fov_kick = maxf(_fov_kick, amount)


func forward() -> Vector3:
	return -camera.global_basis.z


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		var s := sensitivity * (0.3 if is_instance_valid(lock_target) else 1.0)
		yaw -= mm.screen_relative.x * s
		pitch = clampf(pitch - mm.screen_relative.y * s, deg_to_rad(-75.0), deg_to_rad(55.0))


func _process(delta: float) -> void:
	var real_dt := delta / maxf(Engine.time_scale, 0.0001)
	if is_instance_valid(target):
		global_position = target.global_position + Vector3(0, 1.65, 0)
	if is_instance_valid(lock_target):
		_track_lock(real_dt)
	rotation = Vector3(0, yaw, 0)
	pitch_node.rotation = Vector3(pitch, 0, 0)

	_fov_kick = maxf(_fov_kick - real_dt * 30.0, 0.0)
	var goal_fov := base_fov + fov_extra + _fov_kick
	_fov_current = lerpf(_fov_current, goal_fov, 1.0 - exp(-10.0 * real_dt))
	camera.fov = _fov_current

	if trauma > 0.0:
		trauma = maxf(trauma - 1.4 * real_dt, 0.0)
		_shake_t += real_dt * 32.0
		var s := trauma * trauma * shake_strength
		camera.h_offset = 0.35 * s * sin(_shake_t * 1.7)
		camera.v_offset = 0.25 * s * sin(_shake_t * 2.3)
		camera.rotation.z = 0.05 * s * sin(_shake_t * 1.1)
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0
		camera.rotation.z = 0.0


## Steer yaw/pitch so the crosshair sits on the lock target. The camera sits to the right of the
## pivot (arm.position.x), so yaw is nudged left to put the target under the screen center.
func _track_lock(dt: float) -> void:
	var aim: Vector3 = lock_target.call(&"tk_center") if lock_target.has_method(&"tk_center") else lock_target.global_position
	var to := aim - global_position
	var flat := Vector2(to.x, to.z).length()
	if flat < 1.5:
		return
	var want_yaw := atan2(-to.x, -to.z) + asin(clampf(arm.position.x / flat, -1.0, 1.0))
	var want_pitch := clampf(atan2(to.y, flat), deg_to_rad(-75.0), deg_to_rad(55.0))
	var t := 1.0 - exp(-lock_rate * dt)
	yaw = lerp_angle(yaw, want_yaw, t)
	pitch = lerpf(pitch, want_pitch, t)
