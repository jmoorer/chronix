class_name MainMenu
extends Node3D
## Title screen: slow orbit over the night city around a levitating telekinetic.

const CONTROLS_TEXT := """WASD move   SHIFT sprint   SPACE jump   MOUSE aim
LMB  tap: Push   hold: charged Force Wave
RMB  hold: Grab (people, bodies, crates, cars)   release: Throw
F  Flight (LV2)   SPACE / CTRL rise and sink   SHIFT boost
R  Lift everything nearby (LV3)   Q  Meteor Slam (LV4)
E  hold: Bullet Shield, release to fire back (LV5)
ESC  pause"""

var _cam: Camera3D
var _rig: DummyRig
var _orbiters: Array[MeshInstance3D] = []
var _t := 0.0
var _title: Label
var _controls: Label
var _font: SystemFont


func _ready() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.setup_environment(self, true)
	CityBuilder.build(self, false)

	_cam = Camera3D.new()
	_cam.fov = 60.0
	_cam.far = 900.0
	add_child(_cam)
	_cam.make_current()

	_rig = DummyRig.new()
	_rig.body_color = Color(0.13, 0.14, 0.18)
	_rig.limb_color = Color(0.88, 0.74, 0.32)
	_rig.accent_color = Color(0.22, 0.27, 0.36)
	_rig.joint_color = Color(0.08, 0.08, 0.1)
	_rig.glow_color = Color(0.35, 0.8, 1.0, 1.0)
	_rig.flying = true
	_rig.position = Vector3(0, 14, 0)
	add_child(_rig)
	_rig.set_glow(Powers.TK_COLOR, 0.6)

	var glow := OmniLight3D.new()
	glow.light_color = Powers.TK_COLOR
	glow.light_energy = 1.0
	glow.omni_range = 10.0
	glow.position = Vector3(0, 15, 0)
	add_child(glow)

	var crate_mat := StandardMaterial3D.new()
	crate_mat.albedo_color = Color(0.55, 0.38, 0.2)
	crate_mat.emission_enabled = true
	crate_mat.emission = Powers.TK_COLOR
	crate_mat.emission_energy_multiplier = 0.12
	for i in 10:
		var mi := MeshInstance3D.new()
		var b := BoxMesh.new()
		var s := randf_range(0.3, 0.7)
		b.size = Vector3(s, s, s)
		mi.mesh = b
		mi.material_override = crate_mat
		add_child(mi)
		_orbiters.append(mi)

	_build_ui()


func _build_ui() -> void:
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Impact", "Futura", "Helvetica Neue", "Arial Black", "Sans-Serif"])
	_font.font_weight = 800
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_right = 0
	root.offset_bottom = 0
	layer.add_child(root)

	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.35)
	shade.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	shade.offset_right = 640
	root.add_child(shade)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	box.offset_left = 90
	box.offset_top = -280
	box.offset_right = 620
	box.offset_bottom = 280
	box.add_theme_constant_override(&"separation", 16)
	root.add_child(box)

	_title = Label.new()
	_title.text = "CHRONIX"
	_title.add_theme_font_override(&"font", _font)
	_title.add_theme_font_size_override(&"font_size", 140)
	_title.add_theme_color_override(&"font_color", Color(0.75, 0.92, 1.0))
	_title.add_theme_color_override(&"font_outline_color", Color(0.1, 0.4, 0.7, 0.8))
	_title.add_theme_constant_override(&"outline_size", 14)
	box.add_child(_title)

	var tag := Label.new()
	tag.text = "The more you use it, the stronger it gets."
	tag.add_theme_font_override(&"font", _font)
	tag.add_theme_font_size_override(&"font_size", 26)
	tag.add_theme_color_override(&"font_color", Color(0.9, 0.85, 0.8))
	box.add_child(tag)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 30)
	box.add_child(spacer)

	_menu_button(box, "PLAY", _on_play)
	_menu_button(box, "CONTROLS", _on_controls)
	_menu_button(box, "QUIT", func() -> void: get_tree().quit())

	_controls = Label.new()
	_controls.text = CONTROLS_TEXT
	_controls.add_theme_font_size_override(&"font_size", 17)
	_controls.add_theme_color_override(&"font_color", Color(0.85, 0.9, 1.0))
	_controls.visible = false
	box.add_child(_controls)


func _menu_button(parent: Control, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(360, 60)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_override(&"font", _font)
	b.add_theme_font_size_override(&"font_size", 34)
	b.pressed.connect(cb)
	b.pressed.connect(Sfx.play.bind(&"click", -6.0, 1.0))
	b.mouse_entered.connect(Sfx.play.bind(&"click", -14.0, 1.6))
	parent.add_child(b)


func _on_play() -> void:
	Sfx.play(&"push", -4.0, 0.9)
	get_tree().change_scene_to_file("res://scenes/game.tscn")


func _on_controls() -> void:
	_controls.visible = not _controls.visible


func _process(delta: float) -> void:
	_t += delta
	var ang := _t * 0.08
	var center := Vector3(0, 14, 0)
	_cam.global_position = center + Vector3(sin(ang) * 11.0, 2.5 + sin(_t * 0.3) * 1.5, cos(ang) * 11.0)
	_cam.look_at(center + Vector3(-3.0 * cos(ang), 0.5, 3.0 * sin(ang)), Vector3.UP)
	_rig.position.y = 14.0 + sin(_t * 1.3) * 0.4
	_rig.rotation.y = _t * 0.2
	for i in _orbiters.size():
		var a := _t * (0.6 + i * 0.05) + i * TAU / _orbiters.size()
		var r := 3.4 + (i % 3) * 1.1
		var o := _orbiters[i]
		o.position = center + Vector3(cos(a) * r, sin(_t * 1.1 + i) * 1.2 + 0.8, sin(a) * r)
		o.rotation = Vector3(_t * 0.7 + i, _t * 0.5, i)
	var flick := 1.0 if fmod(_t, 4.0) > 0.12 else 0.4
	_title.modulate = Color(1, 1, 1, flick)
