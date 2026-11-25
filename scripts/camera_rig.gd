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
		yaw -= mm.screen_relative.x * sensitivity
		pitch = clampf(pitch - mm.screen_relative.y * sensitivity, deg_to_rad(-75.0), deg_to_rad(55.0))


func _process(delta: float) -> void:
	if is_instance_valid(target):
		global_position = target.global_position + Vector3(0, 1.65, 0)
	rotation = Vector3(0, yaw, 0)
	pitch_node.rotation = Vector3(pitch, 0, 0)

	var real_dt := delta / maxf(Engine.time_scale, 0.0001)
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
