class_name MainMenu
extends Node3D
## Title screen: slow orbit over the night city around a levitating kinetic, then kinesis select.

const CONTROLS_TEXT := """WASD move   SHIFT sprint   SPACE jump   MOUSE aim
LMB  tap: primary attack   hold: charged attack
RMB  hold: secondary power (grab / beam)
F  Flight or Dash (LV2)   SPACE / CTRL rise and sink   SHIFT boost
R  Area power (LV3)   Q  Slam / Strike (LV4)   E  Defense (LV5)
Bosses appear at LEVEL 3, 6 and 9.
ESC  pause"""

var _cam: Camera3D
var _rig: DummyRig
var _orbiters: Array[MeshInstance3D] = []
var _t := 0.0
var _title: Label
var _controls: Label
var _font: SystemFont
var _glow: OmniLight3D
var _crate_mat: StandardMaterial3D
var _main_box: Control
var _select: Control
var _cards: Dictionary[StringName, Button] = {}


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

	_glow = OmniLight3D.new()
	_glow.light_energy = 1.0
	_glow.omni_range = 10.0
	_glow.position = Vector3(0, 15, 0)
	add_child(_glow)

	_crate_mat = StandardMaterial3D.new()
	var crate_mat := _crate_mat
	crate_mat.albedo_color = Color(0.55, 0.38, 0.2)
	crate_mat.emission_enabled = true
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
	_preview(Progress.kinesis)


func _preview(id: StringName) -> void:
	var c := Kinesis.color(id)
	_rig.glow_color = Color(c.r, c.g, c.b, 1.0)
	_rig.set_glow(c, 0.6)
	_glow.light_color = c
	_crate_mat.emission = c
	for k: StringName in _cards:
		var sb := _cards[k].get_theme_stylebox(&"normal") as StyleBoxFlat
		sb.border_color = Kinesis.color(k) if k == id else Color(1, 1, 1, 0.12)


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
	_main_box = box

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
	_build_select(root)


func _build_select(root: Control) -> void:
	_select = ColorRect.new()
	(_select as ColorRect).color = Color(0, 0, 0, 0.55)
	_select.set_anchors_preset(Control.PRESET_FULL_RECT)
	_select.visible = false
	root.add_child(_select)

	var head := Label.new()
	head.text = "CHOOSE YOUR KINESIS"
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_theme_font_override(&"font", _font)
	head.add_theme_font_size_override(&"font_size", 64)
	head.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.8))
	head.add_theme_constant_override(&"outline_size", 12)
	head.set_anchors_preset(Control.PRESET_CENTER_TOP)
	head.offset_left = -600
	head.offset_right = 600
	head.offset_top = 70
	head.offset_bottom = 150
	_select.add_child(head)

	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 22)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.set_anchors_preset(Control.PRESET_CENTER)
	row.offset_left = -700
	row.offset_right = 700
	row.offset_top = -190
	row.offset_bottom = 230
	_select.add_child(row)
	for id in Kinesis.ORDER:
		row.add_child(_card(id))

	var back := Button.new()
	back.text = "BACK"
	back.add_theme_font_override(&"font", _font)
	back.add_theme_font_size_override(&"font_size", 28)
	back.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	back.offset_left = -110
	back.offset_right = 110
	back.offset_top = -110
	back.offset_bottom = -56
	back.pressed.connect(func() -> void:
		_select.visible = false
		_main_box.visible = true)
	back.pressed.connect(Sfx.play.bind(&"click", -6.0, 1.0))
	_select.add_child(back)


func _card(id: StringName) -> Button:
	var col := Kinesis.color(id)
	var b := Button.new()
	b.custom_minimum_size = Vector2(320, 420)
	b.focus_mode = Control.FOCUS_NONE
	for state: StringName in [&"normal", &"hover", &"pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.03, 0.04, 0.07, 0.9) if state == &"normal" else Color(col.r * 0.18, col.g * 0.18, col.b * 0.18, 0.95)
		sb.set_corner_radius_all(10)
		sb.set_border_width_all(3)
		sb.border_color = Color(1, 1, 1, 0.12) if state == &"normal" else col
		b.add_theme_stylebox_override(state, sb)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 20
	v.offset_top = 18
	v.offset_right = -20
	v.offset_bottom = -18
	v.add_theme_constant_override(&"separation", 10)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var nm := _card_label(Kinesis.NAMES[id], 34, col)
	nm.add_theme_font_override(&"font", _font)
	v.add_child(nm)
	var blurb := _card_label(Kinesis.BLURBS[id], 17, Color(0.9, 0.9, 0.9))
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.custom_minimum_size = Vector2(280, 0)
	v.add_child(blurb)
	var lines := PackedStringArray()
	var keys := {&"push": "LMB", &"grab": "RMB", &"fly": "F", &"lift": "R", &"slam": "Q", &"shield": "E"}
	for slot: StringName in keys:
		lines.append("%s   %s" % [keys[slot], Kinesis.slot_name(id, slot)])
	var powers := _card_label("\n".join(lines), 18, col.lightened(0.45))
	v.add_child(powers)
	b.mouse_entered.connect(func() -> void:
		_preview(id)
		Sfx.play(&"click", -14.0, 1.6))
	b.pressed.connect(_choose.bind(id))
	_cards[id] = b
	return b


func _card_label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _choose(id: StringName) -> void:
	Progress.kinesis = id
	Sfx.play(&"push", -4.0, 0.9)
	get_tree().change_scene_to_file("res://scenes/game.tscn")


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
	_main_box.visible = false
	_controls.visible = false
	_select.visible = true
	_preview(Progress.kinesis)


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
