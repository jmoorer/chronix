extends Node
## Deterministic render benchmark: empty city, fixed camera yaws, frame time per setting.
## godot --path . res://tests/render_bench.tscn --disable-vsync -- [flags...]
## flags: noshadow s2048 hard nossao noglow nofog nomsaa scale75

var _game: Game


func _ready() -> void:
	_run.call_deferred()


func _frames_ms(n: int) -> float:
	var t0 := Time.get_ticks_usec()
	for i in n:
		await get_tree().process_frame
	return (Time.get_ticks_usec() - t0) / 1000.0 / n


func _run() -> void:
	var flags := OS.get_cmdline_user_args()
	_game = (load("res://scenes/game.tscn") as PackedScene).instantiate() as Game
	add_child(_game)
	await get_tree().process_frame
	_game.spawner.set_process(false)
	for e in get_tree().get_nodes_in_group(&"enemies"):
		e.queue_free()
	var vp := get_viewport()
	for n in _game.get_children():
		var we := n as WorldEnvironment
		if we:
			we.environment.ssao_enabled = not ("nossao" in flags)
			we.environment.glow_enabled = not ("noglow" in flags)
			we.environment.fog_enabled = not ("nofog" in flags)
		var sun := n as DirectionalLight3D
		if sun:
			sun.shadow_enabled = not ("noshadow" in flags)
	if "s2048" in flags:
		RenderingServer.directional_shadow_atlas_set_size(2048, true)
	if "hard" in flags:
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
	if "nomsaa" in flags:
		vp.msaa_3d = Viewport.MSAA_DISABLED
	if "scale75" in flags:
		vp.scaling_3d_scale = 0.75
	await _frames_ms(60)
	var total := 0.0
	var parts := PackedStringArray()
	for i in 4:
		_game.player.cam.yaw = i * PI * 0.5 + 0.3
		await _frames_ms(20)
		var ms: float = await _frames_ms(150)
		total += ms
		parts.append("%.2f" % ms)
	print("BENCH [%s] avg=%.2fms per-view=%s" % [" ".join(flags), total / 4.0, ", ".join(parts)])
	get_tree().quit()
