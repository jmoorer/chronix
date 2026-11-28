class_name Hud
extends CanvasLayer
## In-game HUD, combo feed, level-up banner, toasts, pause and game-over screens.

signal restart_requested
signal menu_requested

const VIGNETTE_SHADER := """
shader_type canvas_item;
uniform vec4 tint : source_color = vec4(0.7, 0.0, 0.0, 1.0);
uniform float amount = 0.0;
uniform float pulse = 0.0;
void fragment() {
	vec2 uv = UV - 0.5;
	float v = smoothstep(0.3, 0.85, length(uv * vec2(1.0, 0.8)) * 1.25);
	float p = 1.0 + pulse * sin(TIME * 6.0) * 0.25;
	COLOR = vec4(tint.rgb, clamp(v * amount * p, 0.0, 1.0));
}
"""

const SLOTS: Array[StringName] = [&"push", &"grab", &"fly", &"lift", &"slam", &"shield", &"dodge"]
const SLOT_KEYS: Dictionary[StringName, String] = {
	&"push": "LMB", &"grab": "RMB", &"fly": "F", &"lift": "R", &"slam": "Q", &"shield": "E", &"dodge": "SHIFT",
}

var player: Player
var font: SystemFont

var _root: Control
var _vignette_mat: ShaderMaterial
var _level_label: Label
var _xp_bar: ProgressBar
var _hp_bar: ProgressBar
var _strain_bar: ProgressBar
var _strain_fill: StyleBoxFlat
var _heat_label: Label
var _kills_label: Label
var _crosshair: Control
var _reticle: Control
var _combo_box: VBoxContainer
var _chain_label: Label
var _banner: Label
var _banner_sub: Label
var _toast: Label
var _hint: Label
var _slot_panels: Dictionary[StringName, Panel] = {}
var _slot_cd: Dictionary[StringName, ColorRect] = {}
var _slot_lock: Dictionary[StringName, Label] = {}
var _pause_panel: Control
var _over_panel: Control
var _over_stats: Label
var _toast_tw: Tween
var _banner_tw: Tween
var _hint_tw: Tween
var _vignette := 0.0
var _perf: Label
var _theme := Color(0.45, 0.82, 1.0)
var _boss: Enemy = null
var _boss_box: Control
var _boss_name: Label
var _boss_bar: ProgressBar


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	font = SystemFont.new()
	font.font_names = PackedStringArray(["Impact", "Futura", "Helvetica Neue", "Arial Black", "Sans-Serif"])
	font.font_weight = 800
	_theme = Progress.theme_color()
	_root = Control.new()
	_place(_root, Control.PRESET_FULL_RECT, Vector2.ZERO)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_build_vignette()
	_build_top_left()
	_build_bottom_left()
	_build_top_right()
	_build_slots()
	_build_center()
	_build_boss_bar()
	_perf = _label("", 16, Color(0.7, 1.0, 0.7), 5)
	_place(_perf, Control.PRESET_TOP_LEFT, Vector2(28, 120))
	_perf.visible = false
	_root.add_child(_perf)
	_build_pause()
	_build_game_over()

	Progress.xp_changed.connect(_on_xp)
	Progress.leveled_up.connect(_on_level_up)
	Progress.combo.connect(_on_combo)
	Progress.heat_changed.connect(_on_heat)
	Progress.message.connect(show_toast)
	Progress.boss_started.connect(_on_boss_started)
	Progress.boss_ended.connect(_on_boss_ended)
	player.health_changed.connect(_on_health)
	Progress.reset()
	_on_health(player.hp, player.max_hp)
	show_hint(Kinesis.hint(Progress.kinesis, &"start"), 12.0)


# --- builders ---------------------------------------------------------------------

func _place(c: Control, preset: Control.LayoutPreset, top_left: Vector2, size: Vector2 = Vector2.ZERO) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = top_left.x
	c.offset_top = top_left.y
	c.offset_right = top_left.x + size.x
	c.offset_bottom = top_left.y + size.y


func _label(text: String, size: int, color: Color = Color.WHITE, outline: int = 8) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override(&"font", font)
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	l.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override(&"outline_size", outline)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _bar(color: Color, size: Vector2) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = size
	b.max_value = 100.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.55)
	bg.set_corner_radius_all(3)
	bg.set_border_width_all(2)
	bg.border_color = Color(1, 1, 1, 0.15)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(3)
	b.add_theme_stylebox_override(&"background", bg)
	b.add_theme_stylebox_override(&"fill", fill)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


func _build_vignette() -> void:
	var r := ColorRect.new()
	_place(r, Control.PRESET_FULL_RECT, Vector2.ZERO)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = VIGNETTE_SHADER
	_vignette_mat = ShaderMaterial.new()
	_vignette_mat.shader = sh
	r.material = _vignette_mat
	_root.add_child(r)


func _build_top_left() -> void:
	var box := VBoxContainer.new()
	box.position = Vector2(28, 22)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(box)
	box.add_child(_label(Kinesis.NAMES[Progress.kinesis], 16, _theme.lightened(0.2), 6))
	_level_label = _label("LEVEL 1", 40, Color.WHITE)
	box.add_child(_level_label)
	_xp_bar = _bar(_theme, Vector2(300, 12))
	box.add_child(_xp_bar)


func _build_bottom_left() -> void:
	var box := VBoxContainer.new()
	_place(box, Control.PRESET_BOTTOM_LEFT, Vector2(28, -150))
	box.add_theme_constant_override(&"separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(box)
	box.add_child(_label("HEALTH", 16, Color(1, 0.6, 0.6), 6))
	_hp_bar = _bar(Color(0.9, 0.22, 0.2), Vector2(340, 18))
	box.add_child(_hp_bar)
	box.add_child(_label("STRAIN", 16, _theme.lightened(0.2), 6))
	_strain_bar = _bar(_theme, Vector2(340, 14))
	_strain_fill = _strain_bar.get_theme_stylebox(&"fill") as StyleBoxFlat
	box.add_child(_strain_bar)


func _build_top_right() -> void:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(270, 0)
	_place(box, Control.PRESET_TOP_RIGHT, Vector2(-300, 22), Vector2(270, 0))
	box.alignment = BoxContainer.ALIGNMENT_END
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(box)
	var cap := _label("POLICE HEAT", 16, Color(0.7, 0.75, 1.0), 6)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(cap)
	_heat_label = _label("☆☆☆☆☆", 40, Color(1.0, 0.85, 0.3))
	_heat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_heat_label)
	_kills_label = _label("TAKEDOWNS 0", 18, Color(0.9, 0.9, 0.9), 6)
	_kills_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_kills_label)


func _build_slots() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(row)
	for id in SLOTS:
		var p := Panel.new()
		p.custom_minimum_size = Vector2(104, 74)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.03, 0.06, 0.1, 0.75)
		sb.set_corner_radius_all(6)
		sb.set_border_width_all(2)
		sb.border_color = Color(_theme.r, _theme.g, _theme.b, 0.35)
		p.add_theme_stylebox_override(&"panel", sb)
		row.add_child(p)
		var key := _label(SLOT_KEYS[id], 22, _theme.lightened(0.25), 6)
		key.position = Vector2(8, 4)
		p.add_child(key)
		var nm := _label(Progress.power_name(id), 14, Color.WHITE, 5)
		nm.position = Vector2(8, 44)
		nm.size = Vector2(92, 20)
		nm.clip_text = true
		p.add_child(nm)
		var cd := ColorRect.new()
		cd.color = Color(0, 0, 0, 0.6)
		cd.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cd.position = Vector2.ZERO
		cd.size = Vector2(104, 0)
		p.add_child(cd)
		var lock := _label("LV %d" % Progress.unlock_level(id), 20, Color(1, 0.5, 0.4), 6)
		lock.position = Vector2(52, 6)
		p.add_child(lock)
		_slot_panels[id] = p
		_slot_cd[id] = cd
		_slot_lock[id] = lock
	var w := row.get_combined_minimum_size().x
	_place(row, Control.PRESET_CENTER_BOTTOM, Vector2(-w * 0.5, -100), Vector2(w, 74))


func _build_center() -> void:
	_crosshair = Control.new()
	_place(_crosshair, Control.PRESET_CENTER, Vector2.ZERO)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.draw.connect(_draw_crosshair)
	_root.add_child(_crosshair)

	_reticle = Control.new()
	_place(_reticle, Control.PRESET_FULL_RECT, Vector2.ZERO)
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle.draw.connect(_draw_reticle)
	_root.add_child(_reticle)

	_combo_box = VBoxContainer.new()
	_combo_box.custom_minimum_size = Vector2(420, 0)
	_place(_combo_box, Control.PRESET_CENTER_RIGHT, Vector2(-460, -160), Vector2(420, 0))
	_combo_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_combo_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_combo_box)
	_chain_label = _label("", 30, Color(1, 0.85, 0.3))
	_place(_chain_label, Control.PRESET_CENTER_RIGHT, Vector2(-460, -210), Vector2(420, 40))
	_chain_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(_chain_label)

	_banner = _label("", 64, Color(0.6, 0.9, 1.0), 12)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_banner, Control.PRESET_CENTER_TOP, Vector2(-600, 160), Vector2(1200, 80))
	_banner.pivot_offset = Vector2(600, 40)
	_banner.modulate.a = 0.0
	_root.add_child(_banner)
	_banner_sub = _label("", 26, Color.WHITE, 8)
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_banner_sub, Control.PRESET_CENTER_TOP, Vector2(-600, 240), Vector2(1200, 40))
	_banner_sub.modulate.a = 0.0
	_root.add_child(_banner_sub)

	_toast = _label("", 24, Color(1, 0.95, 0.8), 8)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_toast, Control.PRESET_CENTER_BOTTOM, Vector2(-600, -160), Vector2(1200, 36))
	_toast.modulate.a = 0.0
	_root.add_child(_toast)

	_hint = _label("", 20, Color(0.8, 0.92, 1.0), 6)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_place(_hint, Control.PRESET_CENTER_TOP, Vector2(-460, 24), Vector2(920, 60))
	_hint.modulate.a = 0.0
	_root.add_child(_hint)


func _build_boss_bar() -> void:
	_boss_box = VBoxContainer.new()
	_boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(_boss_box, Control.PRESET_CENTER_TOP, Vector2(-360, 92), Vector2(720, 0))
	_boss_box.visible = false
	_root.add_child(_boss_box)
	_boss_name = _label("", 26, Color(1.0, 0.45, 0.4), 8)
	_boss_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_box.add_child(_boss_name)
	_boss_bar = _bar(Color(0.85, 0.15, 0.15), Vector2(720, 20))
	_boss_box.add_child(_boss_bar)


func _on_boss_started(boss: Node) -> void:
	_boss = boss as Enemy
	if _boss == null:
		return
	var title: String = boss.get(&"title")
	_boss_name.text = title
	_boss_bar.value = 100.0
	_boss_box.visible = true
	_banner.text = title
	_banner_sub.text = "BOSS ENCOUNTER"
	_show_banner(Color(1.0, 0.4, 0.35))
	Sfx.play(&"boom", 0.0, 0.5)
	Fx.shake(0.4)


func _on_boss_ended(boss: Node) -> void:
	if boss != _boss:
		return
	_boss = null
	_boss_box.visible = false
	_banner.text = "BOSS DEFEATED"
	_banner_sub.text = "Your legend grows."
	_show_banner(Color(1.0, 0.85, 0.4))


func _panel(title: String) -> Control:
	var dim := ColorRect.new()
	_place(dim, Control.PRESET_FULL_RECT, Vector2.ZERO)
	dim.color = Color(0, 0, 0, 0.6)
	dim.visible = false
	_root.add_child(dim)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 14)
	box.custom_minimum_size = Vector2(520, 0)
	_place(box, Control.PRESET_CENTER, Vector2(-260, -260), Vector2(520, 0))
	box.name = "Box"
	dim.add_child(box)
	var t := _label(title, 72, Color(0.6, 0.9, 1.0), 12)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	return dim


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(520, 56)
	b.add_theme_font_override(&"font", font)
	b.add_theme_font_size_override(&"font_size", 28)
	b.pressed.connect(cb)
	b.pressed.connect(Sfx.play.bind(&"click", -6.0, 1.0))
	parent.add_child(b)
	return b


func _build_pause() -> void:
	_pause_panel = _panel("PAUSED")
	var box := _pause_panel.get_node("Box") as VBoxContainer
	var controls := _label(MainMenu.CONTROLS_TEXT, 17, Color(0.9, 0.9, 0.9), 4)
	controls.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(controls)
	_button(box, "RESUME", _resume)
	_button(box, "MAIN MENU", func() -> void: menu_requested.emit())


func _build_game_over() -> void:
	_over_panel = _panel("YOU WERE STOPPED")
	var box := _over_panel.get_node("Box") as VBoxContainer
	_over_stats = _label("", 24, Color.WHITE, 6)
	_over_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_over_stats)
	_button(box, "TRY AGAIN", func() -> void: restart_requested.emit())
	_button(box, "MAIN MENU", func() -> void: menu_requested.emit())


# --- runtime ----------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == KEY_F3:
		_perf.visible = not _perf.visible
	if event.is_action_pressed(&"pause") and not _over_panel.visible:
		if get_tree().paused:
			_resume()
		else:
			get_tree().paused = true
			_pause_panel.visible = true
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_viewport().set_input_as_handled()


func _resume() -> void:
	get_tree().paused = false
	_pause_panel.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func show_game_over() -> void:
	_over_stats.text = "Reached LEVEL %d\nTakedowns: %d\nBest combo chain: x%d" % [Progress.level, Progress.kills, Progress.best_chain]
	_over_panel.visible = true
	_over_panel.modulate.a = 0.0
	_over_panel.create_tween().tween_property(_over_panel, "modulate:a", 1.0, 0.8).set_delay(1.2)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _process(delta: float) -> void:
	if player == null:
		return
	var pw := player.powers
	_strain_bar.value = pw.strain
	var hot := pw.strain / 100.0
	_strain_fill.bg_color = _theme.lerp(Color(1.0, 0.2, 0.2), clampf((hot - 0.5) * 2.0, 0.0, 1.0))
	if pw.overloaded:
		_strain_fill.bg_color = Color(1.0, 0.1, 0.1) if fmod(Time.get_ticks_msec() * 0.008, 2.0) > 1.0 else Color(0.5, 0.05, 0.05)

	var low_hp := 1.0 - player.hp / player.max_hp
	var v := maxf(clampf((hot - 0.6) * 2.5, 0.0, 1.0) * 0.7, clampf((low_hp - 0.4) * 1.6, 0.0, 1.0) * 0.8)
	if pw.overloaded:
		v = 0.9
	_vignette = lerpf(_vignette, v, 1.0 - exp(-6.0 * delta))
	_vignette_mat.set_shader_parameter(&"amount", _vignette)
	_vignette_mat.set_shader_parameter(&"pulse", 1.0 if v > 0.3 else 0.0)

	for id in SLOTS:
		var unlocked := Progress.is_unlocked(id)
		_slot_lock[id].visible = not unlocked
		var p := _slot_panels[id]
		p.modulate = Color(1, 1, 1, 1) if unlocked else Color(0.55, 0.55, 0.6, 0.8)
		var cd_total: float = pw.cooldown_max[id]
		var frac := 0.0
		if cd_total > 0.0:
			frac = clampf(pw.cooldowns[id] / cd_total, 0.0, 1.0)
		if pw.overloaded and unlocked:
			frac = 1.0
		_slot_cd[id].size = Vector2(104, 74.0 * frac)
		var active := false
		match id:
			&"push":
				active = pw.charging
			&"grab":
				active = pw.held != null or pw.beaming
			&"fly":
				active = player.flying or pw.cooldowns[id] > 0.0 and not pw.has_flight()
			&"shield":
				active = pw.shield_active
			&"slam":
				active = pw.slamming
			&"dodge":
				active = player.is_dodging()
		var sb := p.get_theme_stylebox(&"panel") as StyleBoxFlat
		sb.border_color = _theme.lightened(0.3) if active else Color(_theme.r, _theme.g, _theme.b, 0.35)
	_kills_label.text = "TAKEDOWNS %d" % Progress.kills
	if _perf.visible:
		_perf.text = "FPS %d   %.1f ms\ndraw calls %d   tris %dk\nnodes %d   enemies %d" % [
			Engine.get_frames_per_second(), 1000.0 / maxf(Engine.get_frames_per_second(), 1.0),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0),
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			get_tree().get_nodes_in_group(&"enemies").size()]
	if _boss and is_instance_valid(_boss):
		_boss_bar.value = lerpf(_boss_bar.value, _boss.hp / _boss.max_hp * 100.0, 1.0 - exp(-10.0 * delta))
	_crosshair.queue_redraw()
	_reticle.queue_redraw()


## Hard lock: four spinning brackets + LOCK tag. Soft lock: a faint ring on what powers will snap to.
func _draw_reticle() -> void:
	var pw := player.powers
	var cam := player.cam.camera
	var locked := pw.lock_target != null and is_instance_valid(pw.lock_target)
	var t: Enemy = pw.lock_target if locked else pw.aim_target()
	if t == null or not is_instance_valid(t):
		return
	var world := t.tk_center()
	if cam.is_position_behind(world):
		return
	var p := cam.unproject_position(world)
	var dist := cam.global_position.distance_to(world)
	var r := clampf(900.0 / maxf(dist, 1.0), 18.0, 60.0)
	var col := _theme.lightened(0.35)
	if not locked:
		_reticle.draw_arc(p, r * 0.8, 0.0, TAU, 32, Color(col.r, col.g, col.b, 0.35), 1.5, true)
		return
	var spin := Time.get_ticks_msec() * 0.0015
	for i in 4:
		var a := spin + i * PI * 0.5
		_reticle.draw_arc(p, r, a - 0.35, a + 0.35, 10, col, 3.0, true)
	_reticle.draw_circle(p, 3.0, col)
	_reticle.draw_string(font, p + Vector2(-22, -r - 8), "LOCK", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, col)


func _draw_crosshair() -> void:
	var pw := player.powers
	var col := Color(1, 1, 1, 0.85)
	if pw.held != null or pw.beaming:
		col = _theme.lightened(0.3)
	var r := 10.0 + pw.charge * 14.0
	_crosshair.draw_circle(Vector2.ZERO, 2.5, col)
	_crosshair.draw_arc(Vector2.ZERO, r, 0.0, TAU, 32, Color(col.r, col.g, col.b, 0.5), 2.0, true)
	if pw.charge > 0.0:
		_crosshair.draw_arc(Vector2.ZERO, r + 5.0, -PI * 0.5, -PI * 0.5 + TAU * pw.charge, 32, _theme.lightened(0.3), 3.0, true)
	if pw.caught.size() > 0:
		_crosshair.draw_string(font, Vector2(18, 30), "x%d" % pw.caught.size(), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, _theme.lightened(0.3))


func _on_health(hp: float, max_hp: float) -> void:
	_hp_bar.value = hp / max_hp * 100.0


func _on_xp(_xp: int, level: int, into: int, span: int) -> void:
	_level_label.text = "LEVEL %d" % level
	_xp_bar.value = float(into) / float(maxi(span, 1)) * 100.0
	if level >= Progress.LEVEL_XP.size():
		_xp_bar.value = 100.0


func _on_level_up(level: int, unlocked: StringName) -> void:
	Sfx.play(&"levelup", 0.0)
	Fx.shake(0.3)
	_banner.text = "POWER SURGE  -  LEVEL %d" % level
	if unlocked != &"":
		_banner_sub.text = "NEW POWER: %s  [%s]" % [Progress.power_name(unlocked), SLOT_KEYS[unlocked]]
		show_hint(Kinesis.hint(Progress.kinesis, unlocked), 9.0)
	else:
		_banner_sub.text = "Your powers grow stronger  (+18% force)"
	if level == 3 and Progress.kinesis == &"tk":
		_banner_sub.text += "   -  You can now lift cars"
	_show_banner(Color(0.6, 0.9, 1.0))
	if player:
		Fx.ring(player.global_position + Vector3.UP * 0.2, 6.0, _theme, 0.8)
		Fx.burst(player.chest(), _theme, 40, 6.0, 0.1, 1.0, Vector3.UP, 60.0, 2.0)


func _show_banner(col: Color) -> void:
	_banner.add_theme_color_override(&"font_color", col)
	if _banner_tw:
		_banner_tw.kill()
	_banner.scale = Vector2(1.6, 1.6)
	_banner_tw = create_tween().set_parallel()
	_banner_tw.tween_property(_banner, "modulate:a", 1.0, 0.15)
	_banner_tw.tween_property(_banner_sub, "modulate:a", 1.0, 0.3)
	_banner_tw.tween_property(_banner, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tw.chain().tween_interval(2.6)
	_banner_tw.chain().set_parallel().tween_property(_banner, "modulate:a", 0.0, 0.5)
	_banner_tw.tween_property(_banner_sub, "modulate:a", 0.0, 0.5)


func _on_combo(combo_name: String, bonus: int, chain: int) -> void:
	Sfx.play(&"combo", -4.0, 1.0 + minf(chain * 0.05, 0.5))
	var l := _label("%s  +%d" % [combo_name, bonus], 34, Color(1.0, 0.9, 0.4), 10)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.custom_minimum_size = Vector2(420, 40)
	l.pivot_offset = Vector2(420, 20)
	_combo_box.add_child(l)
	_combo_box.move_child(l, 0)
	while _combo_box.get_child_count() > 5:
		_combo_box.get_child(_combo_box.get_child_count() - 1).queue_free()
		break
	l.scale = Vector2(1.7, 1.7)
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.6)
	tw.tween_property(l, "modulate:a", 0.0, 0.5)
	tw.tween_callback(l.queue_free)
	if chain >= 2:
		_chain_label.text = "COMBO x%d" % chain
		_chain_label.modulate.a = 1.0
		_chain_label.scale = Vector2(1.3, 1.3)
		_chain_label.pivot_offset = Vector2(420, 20)
		var ct := _chain_label.create_tween()
		ct.tween_property(_chain_label, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		ct.tween_interval(2.5)
		ct.tween_property(_chain_label, "modulate:a", 0.0, 0.6)


func _on_heat(heat: float) -> void:
	var stars := int(ceil(heat - 0.05))
	var s := ""
	for i in 5:
		s += "★" if i < stars else "☆"
	_heat_label.text = s


func show_toast(text: String) -> void:
	_toast.text = text
	if _toast_tw:
		_toast_tw.kill()
	_toast.modulate.a = 1.0
	_toast_tw = create_tween()
	_toast_tw.tween_interval(3.0)
	_toast_tw.tween_property(_toast, "modulate:a", 0.0, 0.6)


func show_hint(text: String, duration: float) -> void:
	_hint.text = text
	if _hint_tw:
		_hint_tw.kill()
	_hint_tw = create_tween()
	_hint_tw.tween_property(_hint, "modulate:a", 1.0, 0.4)
	_hint_tw.tween_interval(duration)
	_hint_tw.tween_property(_hint, "modulate:a", 0.0, 0.8)
