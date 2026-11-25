class_name Game
extends Node3D
## Gameplay root: lighting, city, player, spawner and HUD.

var player: Player
var hud: Hud
var spawner: Spawner


func _ready() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	Progress.reset()
	setup_environment(self, false)
	var points := CityBuilder.build(self)

	player = Player.new()
	player.position = Vector3(0, 0.2, 6)
	add_child(player)
	player.died.connect(_on_player_died)

	spawner = Spawner.new()
	spawner.player = player
	spawner.world = self
	spawner.points = points
	add_child(spawner)
	spawner.start()

	hud = Hud.new()
	hud.player = player
	add_child(hud)
	hud.restart_requested.connect(_restart)
	hud.menu_requested.connect(_to_menu)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


static func setup_environment(root: Node3D, menu: bool) -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-28, -135, 0) if not menu else Vector3(-12, -120, 0)
	sun.light_color = Color(1.0, 0.72, 0.5)
	sun.light_energy = 1.6 if not menu else 0.9
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	root.add_child(sun)

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.12, 0.14, 0.32)
	sky_mat.sky_horizon_color = Color(0.95, 0.5, 0.32)
	sky_mat.ground_horizon_color = Color(0.4, 0.25, 0.2)
	sky_mat.ground_bottom_color = Color(0.08, 0.07, 0.08)
	sky_mat.sun_angle_max = 20.0
	if menu:
		sky_mat.sky_top_color = Color(0.03, 0.04, 0.1)
		sky_mat.sky_horizon_color = Color(0.35, 0.18, 0.3)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.1
	env.ssao_enabled = true
	env.fog_enabled = true
	env.fog_light_color = Color(0.55, 0.42, 0.45) if not menu else Color(0.15, 0.1, 0.2)
	env.fog_density = 0.006 if not menu else 0.012
	env.fog_sky_affect = 0.3
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	root.add_child(world_env)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		if not get_tree().paused and not player.dead and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_player_died() -> void:
	hud.show_game_over()


func _restart() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()


func _to_menu() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
