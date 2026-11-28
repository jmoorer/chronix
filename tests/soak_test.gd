extends Node
## Soak test: a bot spams powers for a while and logs frame time and scene growth every few seconds.
## godot --path . res://tests/soak_test.tscn --disable-vsync -- <kinesis> <seconds>

const LOG_EVERY := 10.0

var _game: Game
var _ms := PackedFloat64Array()
var _last := 0
var _t := 0.0
var _log_t := 0.0
var _act_t := 0.0
var _duration := 120.0
var _flags: PackedStringArray = []


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	Progress.kinesis = StringName(args[0]) if args.size() > 0 else &"pyro"
	_duration = float(args[1]) if args.size() > 1 else 120.0
	_flags = args.slice(2)
	_game = (load("res://scenes/game.tscn") as PackedScene).instantiate() as Game
	add_child(_game)
	for n in _game.get_children():
		var we := n as WorldEnvironment
		if we:
			if &"nossao" in _flags:
				we.environment.ssao_enabled = false
			if &"noglow" in _flags:
				we.environment.glow_enabled = false
			if &"nofog" in _flags:
				we.environment.fog_enabled = false
		var sun := n as DirectionalLight3D
		if sun and &"noshadow" in _flags:
			sun.shadow_enabled = false
		if sun and &"near" in _flags:
			sun.directional_shadow_max_distance = 60.0
	if &"s2048" in _flags:
		RenderingServer.directional_shadow_atlas_set_size(2048, true)
	if &"hard" in _flags:
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
	if &"noground" in _flags:
		var city := _game.get_node("City")
		((city.get_child(0) as Node).get_child(1) as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_last = Time.get_ticks_usec()
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)


func _process(delta: float) -> void:
	var now := Time.get_ticks_usec()
	_ms.append((now - _last) / 1000.0)
	_last = now
	_t += delta / maxf(Engine.time_scale, 0.01)
	if _t < 2.0:
		return
	var player := _game.player
	player.hp = player.max_hp
	if Progress.level < 7 and Engine.get_process_frames() % 60 == 0:
		Progress.add_xp(30)
	Progress.heat = 4.0
	if &"idle" in _flags:
		for e in get_tree().get_nodes_in_group(&"enemies"):
			e.queue_free()
		_act_t = 1.0
	_act_t -= delta
	if _act_t <= 0.0:
		_act_t = 0.25
		_act(player)
	_log_t += delta / maxf(Engine.time_scale, 0.01)
	if _log_t >= LOG_EVERY:
		_log_t = 0.0
		_report()
	if _t >= _duration:
		_report()
		get_tree().quit()


func _act(player: Player) -> void:
	var pw := player.powers
	pw.strain = 0.0
	pw.overloaded = false
	var target: Enemy = null
	var best := INF
	for n in get_tree().get_nodes_in_group(&"enemies_alive"):
		var e := n as Enemy
		var d := e.global_position.distance_to(player.global_position)
		if d < best:
			best = d
			target = e
	if target and best > 14.0:
		var to := target.global_position - player.global_position
		player.global_position += to.normalized() * minf(best - 10.0, 8.0) + Vector3.UP * 0.1
	if target:
		var to := target.tk_center() - player.cam.camera.global_position
		player.cam.yaw = atan2(-to.x, -to.z)
	match randi() % 6:
		0, 1:
			pw._fire_push(randf())
		2:
			if pw.cooldowns[&"lift"] <= 0.0 and Progress.is_unlocked(&"lift"):
				pw._lift()
		3:
			if pw.cooldowns[&"slam"] <= 0.0 and Progress.is_unlocked(&"slam") and not pw.slamming:
				pw._start_slam()
		4:
			pw._fire_push(1.0)
		5:
			if pw is ElectroPowers:
				pw.cooldowns[&"fly"] = 0.0
				pw._on_fly_pressed()
	# Dodge whenever it's off cooldown: stresses after-image baking.
	player.dodge(Vector2.from_angle(randf() * TAU))


func _report() -> void:
	var s := _ms.duplicate()
	s.sort()
	var avg := 0.0
	for v in s:
		avg += v / maxf(s.size(), 1)
	var p95 := s[int(s.size() * 0.95)] if s.size() > 0 else 0.0
	var enemies := get_tree().get_nodes_in_group(&"enemies").size()
	var alive := get_tree().get_nodes_in_group(&"enemies_alive").size()
	var vp := get_viewport().get_viewport_rid()
	print("   render cpu=%.2fms gpu=%.2fms  process=%.2fms physics=%.2fms" % [
		RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu(),
		RenderingServer.viewport_get_measured_render_time_gpu(vp),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
	print("t=%5.1fs avg=%5.2fms p95=%5.2fms nodes=%d objs=%d orphans=%d draws=%d prims=%dk enemies=%d alive=%d fx_children=%d tscale=%.2f lvl=%d" % [
		_t, avg, p95,
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		Performance.get_monitor(Performance.OBJECT_COUNT),
		Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0),
		enemies, alive, _game.get_child_count() + get_child_count(), Engine.time_scale, Progress.level])
	_ms.clear()
