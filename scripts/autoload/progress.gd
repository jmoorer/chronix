extends Node
## Power progression, heat (police response) and combo bookkeeping for a run.

signal xp_changed(xp: int, level: int, into_level: int, level_span: int)
signal leveled_up(level: int, unlocked: StringName)
signal combo(combo_name: String, bonus_xp: int, chain: int)
signal heat_changed(heat: float)
signal message(text: String)

const LEVEL_XP: Array[int] = [0, 90, 220, 400, 640, 940, 1300, 1750, 2300, 3000]
const UNLOCKS: Dictionary[int, StringName] = {2: &"fly", 3: &"lift", 4: &"slam", 5: &"shield"}
const POWER_NAMES: Dictionary[StringName, String] = {
	&"push": "PUSH", &"grab": "GRAB", &"fly": "FLIGHT",
	&"lift": "LIFT", &"slam": "METEOR SLAM", &"shield": "BULLET SHIELD",
}
const POWER_HINTS: Dictionary[StringName, String] = {
	&"fly": "Press F (or double-tap SPACE in the air) to fly. SPACE/CTRL to rise and sink, SHIFT to boost.",
	&"lift": "Press R to levitate everything around you. Pushing floating targets deals double damage.",
	&"slam": "Press Q to slam down. The higher you fall from, the bigger the crater.",
	&"shield": "Hold E to catch bullets. Release E or Push to send them back.",
}
const MAX_HEAT := 5.0

var xp: int = 0
var level: int = 1
var heat: float = 0.0
var kills: int = 0
var best_chain: int = 0
var _calm_time: float = 0.0
var _chain: int = 0
var _chain_timer: float = 0.0


func _ready() -> void:
	_setup_input()


func reset() -> void:
	xp = 0
	level = 1
	heat = 0.0
	kills = 0
	best_chain = 0
	_chain = 0
	_calm_time = 0.0
	heat_changed.emit(heat)
	_emit_xp()


func power_mult() -> float:
	return 1.0 + 0.18 * float(level - 1)


func unlock_level(power: StringName) -> int:
	for lv: int in UNLOCKS:
		if UNLOCKS[lv] == power:
			return lv
	return 1


func is_unlocked(power: StringName) -> bool:
	return level >= unlock_level(power)


func add_xp(amount: int) -> void:
	xp += amount
	while level < LEVEL_XP.size() and xp >= LEVEL_XP[level]:
		level += 1
		var unlocked: StringName = UNLOCKS.get(level, &"")
		leveled_up.emit(level, unlocked)
	_emit_xp()


func register_combo(combo_name: String, bonus: int) -> void:
	_chain += 1
	_chain_timer = 3.5
	best_chain = maxi(best_chain, _chain)
	combo.emit(combo_name, bonus, _chain)
	add_xp(bonus + 5 * (_chain - 1))


func add_heat(amount: float) -> void:
	_calm_time = 0.0
	heat = clampf(heat + amount, 0.0, MAX_HEAT)
	heat_changed.emit(heat)


func notify_combat() -> void:
	_calm_time = 0.0


func toast(text: String) -> void:
	message.emit(text)


func _process(delta: float) -> void:
	_calm_time += delta
	if _chain_timer > 0.0:
		_chain_timer -= delta
		if _chain_timer <= 0.0:
			_chain = 0
	if _calm_time > 20.0 and heat > 0.0:
		heat = maxf(heat - 0.12 * delta, 0.0)
		heat_changed.emit(heat)


func _emit_xp() -> void:
	var floor_xp: int = LEVEL_XP[level - 1]
	var span: int = 1
	if level < LEVEL_XP.size():
		span = LEVEL_XP[level] - floor_xp
	xp_changed.emit(xp, level, xp - floor_xp, span)


func _setup_input() -> void:
	_key(&"move_forward", KEY_W)
	_key(&"move_back", KEY_S)
	_key(&"move_left", KEY_A)
	_key(&"move_right", KEY_D)
	_key(&"jump", KEY_SPACE)
	_key(&"sprint", KEY_SHIFT)
	_key(&"descend", KEY_CTRL)
	_key(&"descend", KEY_C)
	_key(&"fly", KEY_F)
	_key(&"lift", KEY_R)
	_key(&"slam", KEY_Q)
	_key(&"shield", KEY_E)
	_key(&"pause", KEY_ESCAPE)
	_key(&"pause", KEY_P)
	_mouse(&"push", MOUSE_BUTTON_LEFT)
	_mouse(&"grab", MOUSE_BUTTON_RIGHT)


func _key(action: StringName, key: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	InputMap.action_add_event(action, ev)


func _mouse(action: StringName, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)
