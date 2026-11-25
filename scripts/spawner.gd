class_name Spawner
extends Node
## Keeps the streets populated: thug crews always, police scaled by heat, rival kinetics late,
## and a boss encounter at levels 3, 6 and 9.

const MAX_ALIVE := 16
const MAX_CORPSES := 10

var player: Player
var world: Node3D
var points: Array[Vector3] = []

var _thug_timer := 6.0
var _cop_timer := 4.0
var _esper_timer := 8.0
var _cops_announced := false
var _announced: Dictionary[Enemy.Kind, bool] = {}
var _boss: Boss = null
var _boss_timer := -1.0
var _boss_queue: Array[Boss.Variant] = []

const BOSS_LEVELS: Dictionary[int, Boss.Variant] = {3: Boss.Variant.CAPTAIN, 6: Boss.Variant.MASTER, 9: Boss.Variant.ECHO}
const KINETIC_WARNINGS: Dictionary[Enemy.Kind, String] = {
	Enemy.Kind.ESPER: "Another telekinetic is hunting you. Purple glow - watch out.",
	Enemy.Kind.PYRO: "A pyrokinetic is coming. Dodge the fireballs, and don't stand in the flames.",
	Enemy.Kind.CRYO: "A cryokinetic is coming. Too much cold will slow you down.",
	Enemy.Kind.ELECTRO: "An electrokinetic is coming. Sidestep when you see the spark line.",
}


func _ready() -> void:
	Progress.leveled_up.connect(_on_level_up)


func _on_level_up(level: int, _unlocked: StringName) -> void:
	if BOSS_LEVELS.has(level):
		_boss_queue.append(BOSS_LEVELS[level])
		if _boss_timer < 0.0:
			_boss_timer = 8.0
		Progress.toast("Something big is coming for you...")
	elif level >= 3:
		Progress.toast("Word is spreading. Tougher enemies are coming for you.")


func boss_alive() -> bool:
	return is_instance_valid(_boss) and not _boss.dead


func spawn_boss(v: Boss.Variant) -> Boss:
	var b := Boss.create(v)
	b.player = player
	b.position = _pick_point(24.0, 38.0) + Vector3.UP * 0.5
	world.add_child(b)
	_boss = b
	Fx.sphere_flash(b.global_position + Vector3.UP * 2.0, 4.0, Color(1, 0.3, 0.25), 0.6)
	Fx.burst(b.global_position + Vector3.UP, Color(1, 0.4, 0.3), 30, 8.0, 0.15, 0.7)
	return b


func _crew_size() -> int:
	return mini(3 + (Progress.level - 1) / 3, 5)


func start() -> void:
	for i in 3:
		var p := _pick_point(22.0, 45.0)
		_spawn_group(Enemy.Kind.THUG, p, 3)


func _process(delta: float) -> void:
	if player == null or player.dead:
		return
	var thugs := 0
	var cops := 0
	var kinetics := 0
	var alive := get_tree().get_nodes_in_group(&"enemies_alive")
	for n in alive:
		var e := n as Enemy
		if e.boss:
			continue
		match e.kind:
			Enemy.Kind.THUG:
				thugs += 1
			Enemy.Kind.COP:
				cops += 1
			_:
				kinetics += 1
	var heat := Progress.heat

	if _boss_timer >= 0.0 and not boss_alive():
		_boss_timer -= delta
		if _boss_timer < 0.0 and not _boss_queue.is_empty():
			spawn_boss(_boss_queue.pop_front())
			if not _boss_queue.is_empty():
				_boss_timer = 0.0
	if boss_alive():
		thugs = maxi(thugs, 4)

	_thug_timer -= delta
	if thugs < 4 and _thug_timer <= 0.0 and alive.size() < MAX_ALIVE:
		_thug_timer = 12.0
		_spawn_group(Enemy.Kind.THUG, _pick_point(35.0, 60.0), _crew_size())

	if heat >= 0.6:
		_cop_timer -= delta
		var max_cops := 1 + int(heat * 1.8) + (Progress.level - 1) / 3
		if cops < max_cops and _cop_timer <= 0.0 and alive.size() < MAX_ALIVE:
			_cop_timer = maxf(9.0 - heat * 1.3, 3.0)
			if not _cops_announced:
				_cops_announced = true
				Progress.toast("Sirens. The police are coming for you.")
			_spawn_group(Enemy.Kind.COP, _pick_point(30.0, 55.0), mini(2 + (Progress.level - 1) / 4, max_cops - cops))

	if heat >= 2.5 or Progress.level >= 4:
		_esper_timer -= delta
		var max_kinetics := 1 + int(heat >= 4.5) + int(Progress.level >= 7)
		if kinetics < max_kinetics and _esper_timer <= 0.0 and not boss_alive():
			_esper_timer = maxf(25.0 - Progress.level, 14.0)
			var kinds: Array[Enemy.Kind] = [Enemy.Kind.ESPER, Enemy.Kind.PYRO, Enemy.Kind.CRYO, Enemy.Kind.ELECTRO]
			var k := kinds[randi() % kinds.size()]
			if not _announced.has(k):
				_announced[k] = true
				Progress.toast(KINETIC_WARNINGS[k])
			_spawn_group(k, _pick_point(28.0, 45.0), 1)

	_cleanup_corpses()


func _pick_point(min_d: float, max_d: float) -> Vector3:
	var origin := player.global_position
	var candidates: Array[Vector3] = []
	for p in points:
		var d := Vector2(p.x - origin.x, p.z - origin.z).length()
		if d >= min_d and d <= max_d:
			candidates.append(p)
	if candidates.is_empty():
		var best := points[0]
		var best_err := INF
		for p in points:
			var err := absf(Vector2(p.x - origin.x, p.z - origin.z).length() - (min_d + max_d) * 0.5)
			if err < best_err:
				best_err = err
				best = p
		return best
	return candidates[randi() % candidates.size()]


func _spawn_group(kind: Enemy.Kind, center: Vector3, count: int) -> void:
	for i in count:
		var e := Enemy.new()
		e.kind = kind
		e.player = player
		var off := Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
		e.position = center + off
		world.add_child(e)
		e.rotation = Vector3.ZERO
		if kind != Enemy.Kind.THUG:
			e.state = Enemy.State.COMBAT
		Fx.burst(e.global_position + Vector3.UP, Color(0.8, 0.8, 0.85), 6, 3.0, 0.1, 0.4)


func _cleanup_corpses() -> void:
	var corpses: Array[Enemy] = []
	for n in get_tree().get_nodes_in_group(&"enemies"):
		var e := n as Enemy
		if e.dead:
			corpses.append(e)
	if corpses.size() <= MAX_CORPSES:
		return
	corpses.sort_custom(func(a: Enemy, b: Enemy) -> bool: return a._dead_time > b._dead_time)
	for i in corpses.size() - MAX_CORPSES:
		corpses[i].queue_free()
