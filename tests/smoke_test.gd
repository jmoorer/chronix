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

	print("kills=", progress.get("kills"), " level=", progress.get("level"), " heat=", progress.get("heat"))
	print("SMOKE FAILS: ", _fail)
	get_tree().quit(1 if _fail > 0 else 0)
