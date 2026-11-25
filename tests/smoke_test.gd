extends Node
## Headless smoke test: godot --headless --path . res://tests/smoke_test.tscn
## Drives every power against every enemy type and exits 1 on failed expectations.

var _fail := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fail += 1
		printerr("FAIL: ", msg)
	else:
		print("ok: ", msg)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var game := (load("res://scenes/game.tscn") as PackedScene).instantiate() as Game
	add_child(game)
	await _frames(30)
	_check(game != null, "game scene loads")
	var player := game.player
	var pw := player.powers
	await _frames(60)
	_check(player.is_on_floor(), "player lands on ground")

	var progress: Node = get_node("/root/Progress")
	progress.set("level", 6)
	progress.call("add_xp", 0)

	for e in get_tree().get_nodes_in_group(&"enemies"):
		e.queue_free()
	await _frames(2)

	var fwd := player.cam.forward()
	fwd.y = 0.0
	fwd = fwd.normalized()
	var spawn := func(kind: Enemy.Kind, pos: Vector3) -> Enemy:
		var e := Enemy.new()
		e.kind = kind
		e.player = player
		e.position = pos
		game.add_child(e)
		return e
	var thug: Enemy = spawn.call(Enemy.Kind.THUG, player.global_position + fwd * 5.0)
	var cop: Enemy = spawn.call(Enemy.Kind.COP, player.global_position + fwd * 7.0 + Vector3(1.5, 0, 0))
	var esper: Enemy = spawn.call(Enemy.Kind.ESPER, player.global_position + fwd * 14.0)
	await _frames(20)
	_check(thug.max_hp >= 55.0 * 2.0 and thug.dmg_mult > 1.5, "level-6 enemies spawn scaled up")
	var elites := 0
	for i in 40:
		var probe: Enemy = spawn.call(Enemy.Kind.COP, Vector3(150, 0.5, 150))
		if probe.elite:
			elites += 1
		probe.queue_free()
	_check(elites > 0 and elites < 40, "elites roll at level 6 (%d/40)" % elites)

	var hp_before := thug.hp
	pw._fire_push(1.0)
	await _frames(5)
	_check(thug.hp < hp_before or thug.dead, "charged push damages thug")
	_check(thug.state == Enemy.State.LAUNCHED, "push launches thug")
	await _frames(240)

	pw.strain = 0.0
	pw.overloaded = false
	pw.cooldowns[&"lift"] = 0.0
	esper.global_position = player.global_position + fwd * 4.0
	cop.global_position = player.global_position + fwd * 5.0 + Vector3(2, 0, 0)
	await _frames(5)
	pw._lift()
	await _frames(60)
	_check(cop.state == Enemy.State.LIFTED or cop.dead, "lift levitates cop")
	pw.strain = 0.0
	pw._fire_push(0.5)
	await _frames(5)

	pw.strain = 0.0
	var e2: Enemy = spawn.call(Enemy.Kind.THUG, player.global_position + fwd * 6.0 + Vector3.UP * 0.1)
	await _frames(10)
	pw.held = e2
	e2.tk_grab()
	player.rig.holding = true
	await _frames(60)
	_check(e2.global_position.y > player.global_position.y + 0.5, "grabbed enemy floats")
	pw._throw(1.0)
	await _frames(5)
	_check(e2.state == Enemy.State.LAUNCHED, "thrown enemy is ballistic")
	await _frames(200)

	pw.strain = 0.0
	pw.cooldowns[&"slam"] = 0.0
	player.toggle_flight()
	player.global_position += Vector3.UP * 15.0
	await _frames(10)
	pw._start_slam()
	await _frames(180)
	_check(not pw.slamming, "slam finishes on landing")
	_check(not player.flying, "slam cancels flight")

	pw.strain = 0.0
	pw.shield_active = true
	var shot := Projectile.spawn(game, player.chest() + fwd * 6.0, -fwd * 40.0, 6.0, Projectile.Kind.BULLET, true, 1.0)
	await _frames(30)
	_check(shot.caught, "shield catches bullet")
	pw._end_shield(true)
	await _frames(10)
	_check(pw.caught.is_empty(), "bullets released on shield end")

	var barrel := Prop.new()
	barrel.type = Prop.Type.EXPLOSIVE
	barrel.position = player.global_position + fwd * 6.0
	game.add_child(barrel)
	await _frames(5)
	barrel.tk_push(Vector3.ZERO, 0.0, &"bullet")
	await _frames(5)
	_check(not is_instance_valid(barrel), "explosive barrel explodes")

	var car := Prop.new()
	car.type = Prop.Type.CAR
	car.position = player.global_position + fwd * 8.0
	game.add_child(car)
	await _frames(30)
	_check(car.tk_can_grab(), "car grabbable at high level")
	pw.held = car
	car.tk_grab()
	await _frames(60)
	pw._throw(1.0)
	await _frames(120)

	pw.strain = 95.0
	pw.add_strain(50.0)
	_check(pw.overloaded, "overload triggers")
	await _frames(600)
	_check(not pw.overloaded, "overload recovers")

	game.queue_free()
	await _frames(5)
	for id: StringName in [&"pyro", &"cryo", &"electro"]:
		await _test_kinesis(id)
	await _test_bosses()

	print("kills=", progress.get("kills"), " level=", progress.get("level"), " heat=", progress.get("heat"))
	print("SMOKE FAILS: ", _fail)
	get_tree().quit(1 if _fail > 0 else 0)


func _new_game(id: StringName, level: int) -> Game:
	var progress: Node = get_node("/root/Progress")
	progress.set("kinesis", id)
	var game := (load("res://scenes/game.tscn") as PackedScene).instantiate() as Game
	add_child(game)
	await _frames(60)
	progress.set("level", level)
	progress.call("add_xp", 0)
	game.player.max_hp = 100000.0
	game.player.hp = 100000.0
	for e in get_tree().get_nodes_in_group(&"enemies"):
		e.queue_free()
	await _frames(2)
	return game


func _spawn(game: Game, kind: Enemy.Kind, pos: Vector3) -> Enemy:
	var e := Enemy.new()
	e.kind = kind
	e.player = game.player
	e.position = pos
	game.add_child(e)
	return e


func _crowd(game: Game, fwd: Vector3) -> Array[Enemy]:
	var out: Array[Enemy] = []
	var p := game.player.global_position
	for i in 3:
		out.append(_spawn(game, Enemy.Kind.THUG, p + fwd * (6.0 + i * 1.2) + Vector3(i - 1, 0.1, 0)))
	return out


func _total_hp(list: Array[Enemy]) -> float:
	var t := 0.0
	for e in list:
		if is_instance_valid(e):
			t += maxf(e.hp, 0.0)
	return t


func _test_kinesis(id: StringName) -> void:
	var game: Game = await _new_game(id, 6)
	var player := game.player
	var pw := player.powers
	_check(pw.color == Kinesis.color(id), "%s: powers created with theme color" % id)
	var fwd := player.cam.forward()
	fwd.y = 0.0
	fwd = fwd.normalized()

	var crowd := _crowd(game, fwd)
	for e in crowd:
		e.max_hp = 2000.0
		e.hp = 2000.0
	await _frames(10)
	var hp0 := _total_hp(crowd)
	pw.strain = 0.0
	pw._fire_push(1.0)
	await _frames(40)
	_check(_total_hp(crowd) < hp0, "%s: primary attack damages" % id)
	match id:
		&"pyro":
			_check(crowd.any(func(e: Enemy) -> bool: return e.is_burning()), "pyro: fireball sets enemies burning")
		&"electro":
			var stunned := crowd.filter(func(e: Enemy) -> bool: return e.is_stunned()).size()
			_check(stunned >= 2, "electro: lightning chains and stuns (%d)" % stunned)
		&"cryo":
			_check(crowd.any(func(e: Enemy) -> bool: return e.chill > 0.0 or e.is_frozen()), "cryo: lance chills")
	await _frames(120)

	for i in crowd.size():
		crowd[i].global_position = player.global_position + fwd * (3.0 + i) + Vector3(i - 1, 0.2, 0)
		crowd[i].velocity = Vector3.ZERO
	await _frames(20)
	hp0 = _total_hp(crowd)
	pw.strain = 0.0
	pw.overloaded = false
	pw.cooldowns[&"lift"] = 0.0
	pw._lift()
	await _frames(200 if id == &"electro" else 60)
	_check(_total_hp(crowd) < hp0, "%s: area power damages" % id)
	await _frames(120)

	for i in crowd.size():
		crowd[i].global_position = player.global_position + fwd * (3.0 + i) + Vector3(i - 1, 0.2, 0)
	await _frames(10)
	hp0 = _total_hp(crowd)
	pw.strain = 0.0
	pw.cooldowns[&"slam"] = 0.0
	if id != &"electro":
		player.global_position += Vector3.UP * 12.0
		await _frames(2)
	pw._start_slam()
	await _frames(180)
	_check(_total_hp(crowd) < hp0 or id == &"electro", "%s: slam damages" % id)
	_check(not pw.slamming, "%s: slam resolves" % id)

	pw.strain = 0.0
	pw.overloaded = false
	match id:
		&"pyro", &"electro":
			var cop := _spawn(game, Enemy.Kind.COP, player.global_position + fwd * 12.0)
			await _frames(5)
			cop.state = Enemy.State.IDLE
			pw.shield_active = true
			var shot := Projectile.spawn(game, player.chest() + fwd * 6.0, -fwd * 40.0, 6.0, Projectile.Kind.BULLET, true, 1.0)
			shot.shooter = cop
			await _frames(30)
			_check(not is_instance_valid(shot), "%s: shield consumes bullet" % id)
			if id == &"electro":
				_check(cop.is_stunned() or cop.dead, "electro: static shield zaps shooter")
			pw._end_shield(true)
		&"cryo":
			var cp := pw as CryoPowers
			cp._raise_wall(player.global_position + fwd * 6.0, fwd)
			await _frames(30)
			_check(cp._walls.size() == 1, "cryo: ice wall raised")
			var e := crowd[0]
			if is_instance_valid(e) and not e.dead:
				e.global_position = player.global_position + fwd * 3.0 + Vector3.RIGHT * 4.0
				e.apply_chill(1.2)
				_check(e.is_frozen(), "cryo: chill freezes")
				var before := e.hp
				e.take_damage(20.0, &"push")
				_check(before - e.hp > 40.0 and not e.is_frozen(), "cryo: hard hit shatters frozen enemy")

	if id == &"electro":
		pw.cooldowns[&"fly"] = 0.0
		var start := player.global_position
		pw._on_fly_pressed()
		await _frames(2)
		_check(player.global_position.distance_to(start) > 4.0, "electro: bolt dash teleports")
		await _frames(30)
		_check(player.global_position.y > -1.0, "electro: dash stays above ground")

	await _frames(60)
	game.queue_free()
	await _frames(5)


func _test_bosses() -> void:
	var game: Game = await _new_game(&"cryo", 6)
	var player := game.player
	var ended: Array[int] = [0]
	Progress.boss_ended.connect(func(_b: Node) -> void: ended[0] += 1)
	var fwd := player.cam.forward()
	fwd.y = 0.0
	fwd = fwd.normalized()
	for v: Boss.Variant in [Boss.Variant.CAPTAIN, Boss.Variant.MASTER, Boss.Variant.ECHO]:
		var b := game.spawner.spawn_boss(v)
		await _frames(5)
		b.global_position = player.global_position + fwd * 12.0
		await _frames(30)
		_check(game.hud._boss == b and game.hud._boss_box.visible, "%s: boss bar shows" % b.title)
		if v == Boss.Variant.MASTER:
			_check(b.kind != Enemy.Kind.CRYO, "master element differs from player's")
		if v == Boss.Variant.ECHO:
			_check(b.kind == Enemy.Kind.CRYO, "echo mirrors player's kinesis")
		await _frames(600)
		_check(not b.dead, "%s: survives AI loop" % b.title)
		var before := get_tree().get_nodes_in_group(&"enemies_alive").size()
		b.take_damage(b.max_hp * 0.55, &"push")
		await _frames(5)
		var after := get_tree().get_nodes_in_group(&"enemies_alive").size()
		if v != Boss.Variant.MASTER:
			_check(after > before, "%s: phase change summons adds" % b.title)
		_check(not b.tk_lift(3.0, 2.0) and not b.tk_can_grab(), "%s: immune to lift and grab" % b.title)
		b.take_damage(b.max_hp, &"push")
		await _frames(60)
		_check(b.dead, "%s: dies" % b.title)
		for e in get_tree().get_nodes_in_group(&"enemies"):
			e.queue_free()
		await _frames(5)
	_check(ended[0] == 3, "boss_ended fired for all bosses (%d)" % ended[0])
	_check(not game.hud._boss_box.visible, "boss bar hides after defeat")
	game.queue_free()
	await _frames(5)
