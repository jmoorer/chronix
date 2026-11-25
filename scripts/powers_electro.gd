class_name ElectroPowers
extends Powers
## Electrokinesis: chain lightning, arc beam, bolt dash (replaces flight), storm field, thunderstrike,
## static shield that zaps whoever shot at you. Stunned enemies take double thunderstrike damage.

const VOLT := Color(1.0, 0.9, 0.3)

var _arc_target: Enemy = null
var _arc_tick := 0.0
var _arc_fx := 0.0
var _storm_time := 0.0
var _storm_tick := 0.0
var _storm_hits := 0
var _static_zaps := 0
var _static_tick := 0.0


func _init() -> void:
	color = VOLT
	cooldown_max = {&"push": 0.35, &"grab": 0.4, &"fly": 1.1, &"lift": 7.0, &"slam": 3.0, &"shield": 0.8}


func has_flight() -> bool:
	return false


func _zap(e: Enemy, dmg: float, stun: float, knock: Vector3 = Vector3.ZERO) -> bool:
	var ok := e.tk_push(knock, dmg, &"lightning") if knock.length() > 0.1 else _plain_hit(e, dmg)
	if not e.dead:
		e.apply_stun(stun)
	Fx.burst(e.tk_center(), VOLT, 6, 5.0, 0.05, 0.2)
	return ok


func _plain_hit(e: Enemy, dmg: float) -> bool:
	e.take_damage(dmg, &"lightning")
	return true


func _spark_props(pos: Vector3, radius: float) -> void:
	for n in get_tree().get_nodes_in_group(&"props"):
		var p := n as Prop
		if p == null or p.type != Prop.Type.EXPLOSIVE or p.tk_center().distance_to(pos) > radius:
			continue
		Fx.lightning(pos, p.tk_center(), VOLT, 0.05, 0.4)
		p.tk_push(Vector3.ZERO, 1.0, &"lightning")
		Progress.register_combo("SPARK", 15)


# --- LMB: chain lightning ------------------------------------------------------------

func _fire_push(c: float) -> void:
	var mult := _mult()
	add_strain(7.0 + 14.0 * c)
	cooldowns[&"push"] = cooldown_max[&"push"]
	_aim_timer = 1.2
	player.rig.play(&"push", 0.45)
	var origin := hand_pos()
	var dmg := (14.0 + 26.0 * c) * mult
	var jumps := 2 + int(c * 3.0) + int(Progress.level / 3)
	var first := enemy_near_crosshair(deg_to_rad(10.0), 38.0)
	Sfx.play(&"bolt", 0.0 + 3.0 * c, 1.3 - 0.3 * c)
	Fx.shake(0.12 + 0.2 * c)
	Fx.fov_kick(3.0 + 4.0 * c)
	if first == null:
		var end := player.aim_point(38.0)
		Fx.lightning(origin, end, VOLT, 0.08 + 0.05 * c, 0.6)
		Fx.burst(end, VOLT, 10, 6.0, 0.06, 0.25)
		_spark_props(end, 2.5)
		for n in _targets():
			var pr := n as Prop
			if pr and pr.tk_center().distance_to(end) < 2.0:
				pr.tk_push(player.aim_dir_from(origin) * 6.0, dmg, &"lightning")
		Progress.add_xp(1)
		return
	var hit: Array[Enemy] = []
	var from := origin
	var cur := first
	while cur != null and hit.size() <= jumps:
		Fx.lightning(from, cur.tk_center(), VOLT, 0.08 + 0.05 * c, 0.6)
		var kb := (cur.tk_center() - from).normalized() * (3.0 + 5.0 * c) + Vector3.UP * 2.0
		_zap(cur, dmg * pow(0.85, hit.size()), 0.6 + 0.6 * c, kb)
		_spark_props(cur.tk_center(), 5.0)
		hit.append(cur)
		from = cur.tk_center()
		var nxt: Enemy = null
		var best := 10.0 + 2.0 * c
		for e in alive_enemies():
			if e in hit:
				continue
			var dd := e.tk_center().distance_to(from)
			if dd < best:
				best = dd
				nxt = e
		cur = nxt
	if hit.size() >= 4:
		Progress.register_combo("CHAIN REACTION", 10 * hit.size())
	if c > 0.6:
		Fx.hit_stop(0.05)
	Progress.add_xp(2 + hit.size() * 4)
	Progress.notify_combat()


# --- RMB: arc beam ---------------------------------------------------------------------

func _handle_grab() -> void:
	if Input.is_action_just_pressed(&"grab") and can_use(&"grab") and not charging:
		_arc_target = enemy_near_crosshair(deg_to_rad(10.0), 28.0)
		if _arc_target == null:
			Fx.lightning(hand_pos(), player.aim_point(20.0), VOLT, 0.03, 0.8, 0.1)
			Sfx.play(&"click", -8.0)
			cooldowns[&"grab"] = cooldown_max[&"grab"]
			return
		beaming = true
		player.rig.aiming = true
		_arc_tick = 0.0
		Sfx.play(&"bolt", -2.0, 0.8)
	elif beaming and not Input.is_action_pressed(&"grab"):
		_end_arc()


func _end_arc() -> void:
	beaming = false
	player.rig.aiming = false
	_arc_target = null
	cooldowns[&"grab"] = cooldown_max[&"grab"]


func _update_hold(delta: float) -> void:
	if not beaming:
		return
	if overloaded or not is_instance_valid(_arc_target) or _arc_target.dead \
			or _arc_target.tk_center().distance_to(player.chest()) > 34.0:
		var next: Enemy = null
		if not overloaded:
			next = enemy_near_crosshair(deg_to_rad(16.0), 28.0)
		if next == null:
			_end_arc()
			return
		_arc_target = next
	add_strain(11.0 * delta)
	var e := _arc_target
	_arc_fx -= delta
	if _arc_fx <= 0.0:
		_arc_fx = 0.05
		Fx.lightning(hand_pos(), e.tk_center(), VOLT, 0.06, 0.45, 0.07)
		if randf() < 0.4:
			Fx.lightning(hand_pos(), e.tk_center(), Color(0.8, 0.9, 1.0), 0.03, 0.8, 0.06)
	_arc_tick -= delta
	if _arc_tick <= 0.0:
		_arc_tick = 0.25
		e.apply_stun(0.4)
		e._quiet_damage(5.0 * _mult(), VOLT)
		Sfx.play(&"bolt", -12.0, randf_range(1.4, 1.8))
		Fx.burst(e.tk_center(), VOLT, 4, 4.0, 0.05, 0.2)
		Progress.notify_combat()
		if randf() < 0.3:
			Progress.add_xp(1)


# --- F: bolt dash ----------------------------------------------------------------------

func _on_fly_pressed() -> void:
	if not can_use(&"fly"):
		return
	cooldowns[&"fly"] = cooldown_max[&"fly"]
	add_strain(10.0)
	var dir := player.cam.forward()
	dir.y = clampf(dir.y, -0.25, 0.45)
	dir = dir.normalized()
	var space := player.get_world_3d().direct_space_state
	var offset := player.chest() - player.global_position
	var start := player.chest()
	var dist := 14.0 * (0.9 + 0.1 * _mult())
	var end := start + dir * dist
	var q := PhysicsRayQueryParameters3D.create(start, end, 1 | 8)
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		end = (hit["position"] as Vector3) - dir * 0.8
	var down := PhysicsRayQueryParameters3D.create(end + Vector3.UP, end - offset - Vector3.UP * 0.5, 1 | 8)
	var floor_hit := space.intersect_ray(down)
	if not floor_hit.is_empty():
		var fy: float = (floor_hit["position"] as Vector3).y
		end.y = maxf(end.y, fy + offset.y + 0.05)
	var hits := 0
	for e in alive_enemies():
		var cp := Geometry3D.get_closest_point_to_segment(e.tk_center(), start, end)
		if cp.distance_to(e.tk_center()) > 1.8:
			continue
		if _zap(e, 20.0 * _mult(), 1.0, dir * 6.0 + Vector3.UP * 7.0):
			hits += 1
	for i in 3:
		Fx.lightning(start, end, VOLT if i < 2 else Color.WHITE, 0.12 - i * 0.03, 0.5, 0.2)
	Fx.burst(start, VOLT, 16, 6.0, 0.08, 0.3)
	player.global_position = end - offset
	player.velocity = dir * 9.0
	Fx.burst(end, VOLT, 20, 8.0, 0.08, 0.35)
	Fx.sphere_flash(end, 1.2, VOLT, 0.2)
	Fx.fov_kick(10.0)
	Fx.shake(0.15)
	Sfx.play(&"bolt", 2.0, 1.0)
	Sfx.play(&"whoosh", -4.0, 1.8)
	_spark_props(end, 3.0)
	if hits >= 2:
		Progress.register_combo("RIDE THE LIGHTNING", 12 * hits)
	Progress.add_xp(1 + hits * 3)
	if hits > 0:
		Progress.notify_combat()


# --- R: storm field --------------------------------------------------------------------

func _lift() -> void:
	add_strain(26.0)
	cooldowns[&"lift"] = cooldown_max[&"lift"]
	_aim_timer = 0.8
	_storm_time = 5.0
	_storm_tick = 0.0
	_storm_hits = 0
	player.rig.play(&"lift", 0.8)
	var ground := player.global_position + Vector3.UP * 0.15
	Fx.ring(ground, 10.0, VOLT, 0.5, Vector3.UP, 0.12)
	Fx.sphere_flash(player.chest(), 2.0, VOLT, 0.3)
	for i in 6:
		var a := TAU * i / 6.0
		Fx.lightning(player.chest(), ground + Vector3(cos(a), 0, sin(a)) * 6.0, VOLT, 0.06, 0.6, 0.2)
	Fx.shake(0.3)
	Sfx.play(&"bolt", 3.0, 0.6)
	Sfx.play(&"lift", -4.0, 1.4)
	Progress.add_xp(4)


func _tick(delta: float) -> void:
	if _storm_time > 0.0:
		_storm_time -= delta
		_storm_tick -= delta
		if _storm_tick <= 0.0:
			_storm_tick = 0.28
			var near := enemies_in_radius(player.chest(), 11.0)
			var top := player.chest() + Vector3.UP * 1.2
			if near.is_empty():
				var a := randf() * TAU
				Fx.lightning(top, player.global_position + Vector3(cos(a), 0.1, sin(a)) * randf_range(2.0, 5.0), VOLT, 0.04, 0.5, 0.1)
			else:
				var e: Enemy = near[randi() % near.size()]
				Fx.lightning(top, e.tk_center(), VOLT, 0.07, 0.6, 0.14)
				Sfx.play(&"bolt", -6.0, randf_range(1.2, 1.6))
				if _zap(e, 7.0 * _mult(), 0.5):
					_storm_hits += 1
				Progress.notify_combat()
		if _storm_time <= 0.0:
			if _storm_hits >= 6:
				Progress.register_combo("STORM CALLER", 4 * _storm_hits)
			Progress.add_xp(_storm_hits * 2)
	if shield_active:
		_static_tick -= delta
		if _static_tick <= 0.0:
			_static_tick = 0.4
			for e in enemies_in_radius(player.chest(), 3.2):
				Fx.lightning(player.chest(), e.tk_center(), VOLT, 0.05, 0.3, 0.1)
				_zap(e, 4.0 * _mult(), 0.6)


# --- Q: thunderstrike ------------------------------------------------------------------

func _start_slam() -> void:
	cooldowns[&"slam"] = cooldown_max[&"slam"]
	add_strain(20.0)
	_aim_timer = 0.9
	var target := player.aim_point(45.0)
	var q := PhysicsRayQueryParameters3D.create(target + Vector3.UP * 2.0, target + Vector3.DOWN * 30.0, 1)
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		target = hit["position"]
	var radius := 5.5 * (0.9 + 0.1 * _mult())
	Fx.telegraph(target, radius, VOLT, 0.5)
	player.rig.play(&"lift", 0.7)
	Sfx.play(&"lift", -4.0, 2.0)
	get_tree().create_timer(0.5).timeout.connect(_thunder.bind(target, radius))


func _thunder(pos: Vector3, radius: float) -> void:
	if not is_inside_tree():
		return
	var dmg := 38.0 * _mult()
	var hits := 0
	var overloads := 0
	for n in _targets():
		var center: Vector3 = n.call(&"tk_center")
		var to := center - pos
		if to.length() > radius:
			continue
		var fall := 1.0 - to.length() / radius * 0.5
		var e := n as Enemy
		var amount := dmg * fall
		if e and e.is_stunned():
			amount *= 2.0
			overloads += 1
		var launch := Vector3(to.x, 0, to.z).normalized() * 6.0 * fall + Vector3.UP * 12.0 * fall
		if n.call(&"tk_push", launch, amount, &"lightning"):
			hits += 1
		if e and not e.dead:
			e.apply_stun(1.4)
	for i in 3:
		var jitter := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * (0.4 + i * 0.6)
		Fx.lightning(pos + Vector3.UP * 45.0 + jitter * 3.0, pos + jitter, Color.WHITE if i == 0 else VOLT, 0.35 - i * 0.08, 1.4, 0.3)
	for i in 6:
		var a := TAU * i / 6.0 + randf()
		Fx.lightning(pos + Vector3.UP * 0.2, pos + Vector3(cos(a), 0.2, sin(a)) * radius, VOLT, 0.06, 0.6, 0.2)
	Fx.sphere_flash(pos, radius * 0.5, VOLT, 0.3)
	Fx.ring(pos + Vector3.UP * 0.1, radius, VOLT, 0.45, Vector3.UP, 0.15)
	Fx.dust(pos, 24, 9.0)
	Fx.shake(0.55)
	Fx.fov_kick(8.0)
	Fx.hit_stop(0.07)
	Sfx.play(&"explode", 0.0, 1.3)
	Sfx.play(&"bolt", 4.0, 0.5)
	_spark_props(pos, radius)
	if overloads > 0:
		Progress.register_combo("OVERLOAD", 20 * overloads)
	if hits >= 3:
		Progress.register_combo("THUNDERSTRIKE", 8 * hits)
	Progress.add_xp(4 + hits * 5)
	if hits > 0:
		Progress.notify_combat()


# --- E: static shield ------------------------------------------------------------------

func catch_projectile(p: Projectile) -> void:
	var shooter := p.shooter as Enemy
	Fx.burst(p.global_position, VOLT, 6, 4.0, 0.05, 0.2)
	if is_instance_valid(shooter) and not shooter.dead:
		Fx.lightning(player.chest(), shooter.tk_center(), VOLT, 0.08, 0.6, 0.18)
		_zap(shooter, 12.0 * _mult(), 0.8)
		_static_zaps += 1
		if _static_zaps == 3:
			Progress.register_combo("STATIC DISCHARGE", 25)
	Sfx.play(&"bolt", -4.0, 1.5)
	p.queue_free()
	Progress.add_xp(1)


func _end_shield(fire: bool) -> void:
	super(fire)
	_static_zaps = 0
