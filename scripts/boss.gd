class_name Boss
extends Enemy
## Boss encounters. Riot Captain (lv 3), Elemental Master (lv 6), The Echo (lv 9, mirrors your kinesis).
## Bosses resist knockback and crowd control, telegraph their big attacks on the ground, and
## call reinforcements at health thresholds.

enum Variant { CAPTAIN, MASTER, ECHO }

const TITLES: Dictionary[Variant, String] = {
	Variant.CAPTAIN: "RIOT CAPTAIN", Variant.MASTER: "ELEMENTAL MASTER", Variant.ECHO: "THE ECHO",
}
const SCALE := 1.6
const MODELS_BY_VARIANT: Dictionary[Variant, StringName] = {
	Variant.CAPTAIN: &"boss_captain", Variant.MASTER: &"boss_master", Variant.ECHO: &"boss_echo",
}

var variant: Variant = Variant.CAPTAIN
var title := ""

var _phase_marks: Array[float] = []
var _mode: StringName = &""
var _mode_time := 0.0
var _charge_dir := Vector3.ZERO
var _special_cd := 7.0
var _nova_cd := 5.0
var _burst_left := 0
var _burst_timer := 0.0
var _blink_cd := 4.0
var _cycle := 0


static func kind_for_kinesis(id: StringName) -> Enemy.Kind:
	match id:
		&"pyro":
			return Enemy.Kind.PYRO
		&"cryo":
			return Enemy.Kind.CRYO
		&"electro":
			return Enemy.Kind.ELECTRO
	return Enemy.Kind.ESPER


static func create(v: Variant) -> Boss:
	var b := Boss.new()
	b.variant = v
	b.boss = true
	match v:
		Variant.CAPTAIN:
			b.kind = Enemy.Kind.COP
		Variant.MASTER:
			var options: Array[Enemy.Kind] = [Enemy.Kind.PYRO, Enemy.Kind.CRYO, Enemy.Kind.ELECTRO]
			options.erase(kind_for_kinesis(Progress.kinesis))
			b.kind = options[randi() % options.size()]
		Variant.ECHO:
			b.kind = kind_for_kinesis(Progress.kinesis)
	return b


func _ready() -> void:
	super()
	for c in get_children():
		var cs := c as CollisionShape3D
		if cs and cs.shape is CapsuleShape3D:
			var cap := CapsuleShape3D.new()
			cap.radius = 0.35 * SCALE
			cap.height = 1.8 * SCALE
			cs.shape = cap
			cs.position = Vector3(0, 0.9 * SCALE, 0)
	_add_tag(title, Color(1.0, 0.35, 0.3), 2.0 * SCALE + 0.5)
	state = State.COMBAT
	Progress.boss_started.emit.call_deferred(self)


func _setup_kind() -> void:
	super()
	rig.character = MODELS_BY_VARIANT[variant]
	rig.combat_idle = variant == Variant.CAPTAIN
	rig.scale = Vector3.ONE * SCALE
	knock_resist = 0.8
	cc_resist = 0.6
	title = TITLES[variant]
	match variant:
		Variant.CAPTAIN:
			max_hp = 900.0
			speed = 5.0
			rig.glow_color = Color(1.0, 0.25, 0.2, 1.0)
			_phase_marks = [0.66, 0.33]
			_attack_cd = 2.0
		Variant.MASTER:
			max_hp = 1100.0
			speed = 6.0
			title = "%s MASTER" % KINETIC_NAMES[kind]
			_phase_marks = [0.5]
		Variant.ECHO:
			max_hp = 1300.0
			speed = 7.0
			var c := element_color(kind)
			if kind == Enemy.Kind.ESPER:
				c = Progress.theme_color()
			rig.glow_color = Color(c.r, c.g, c.b, 1.0)
			_phase_marks = [0.5]


func _xp(base: float) -> int:
	return int(base * 6.0 * (1.0 + 0.1 * tier))


func _hp_frac() -> float:
	return hp / max_hp


func _enraged() -> bool:
	return _phase_marks.size() < (2 if variant == Variant.CAPTAIN else 1)


func _on_damaged() -> void:
	while not _phase_marks.is_empty() and _hp_frac() <= _phase_marks[0] and not dead:
		_phase_marks.pop_front()
		_phase_change()


func _phase_change() -> void:
	Fx.shake(0.4)
	Fx.sphere_flash(tk_center(), 3.5, element_color(kind) if variant != Variant.CAPTAIN else Color(1, 0.3, 0.2), 0.4)
	Sfx.play(&"boom", 0.0, 0.7)
	match variant:
		Variant.CAPTAIN:
			Progress.toast("RIOT CAPTAIN: \"Backup, now!\"")
			_summon(Enemy.Kind.COP, 3)
		Variant.MASTER:
			Progress.toast("%s is ENRAGED." % title)
			rate_mult *= 0.7
		Variant.ECHO:
			Progress.toast("THE ECHO splits!")
			_summon(kind, 2)


func _summon(k: Enemy.Kind, count: int) -> void:
	for i in count:
		var e := Enemy.new()
		e.kind = k
		e.player = player
		var a := TAU * i / count + randf()
		e.position = global_position + Vector3(cos(a), 0.5, sin(a)) * 4.0
		get_parent().add_child(e)
		e.state = State.COMBAT
		if variant == Variant.ECHO:
			e.max_hp *= 0.6
			e.hp = e.max_hp
			e.rig.glow_color = rig.glow_color
		Fx.burst(e.global_position + Vector3.UP, element_color(k), 14, 5.0, 0.12, 0.5)


func _on_died() -> void:
	_mode = &""
	Progress.add_xp(_xp(100))
	Progress.register_combo("BOSS DEFEATED", 200)
	Progress.boss_ended.emit(self)
	Fx.hit_stop(0.5, 0.15)
	Fx.shake(0.8)
	Fx.sphere_flash(tk_center(), 6.0, Color(1, 0.9, 0.6), 0.6)
	Fx.burst(tk_center(), Color(1, 0.85, 0.4), 60, 14.0, 0.18, 1.2)
	Sfx.play(&"explode", 2.0, 0.7)


# --- combat ----------------------------------------------------------------------------

func _combat_kind(delta: float, d: float, dir: Vector3) -> void:
	match variant:
		Variant.CAPTAIN:
			_captain(delta, d, dir)
		_:
			_caster(delta, d, dir)


func threat_eta() -> float:
	if dead or not is_instance_valid(player):
		return INF
	if _mode == &"charge":
		var to := player.global_position - global_position
		var flat := Vector3(to.x, 0, to.z)
		if flat.normalized().dot(_charge_dir) > 0.8:
			return maxf(flat.length() - 2.4, 0.0) / 21.0
		return INF
	return super()


## Ground-telegraphed hit. Element decides visuals and status.
func _zone_strike(pos: Vector3, radius: float, delay: float, dmg: float, element: Enemy.Kind) -> void:
	Fx.telegraph(pos, radius, element_color(element), delay)
	if is_instance_valid(player):
		player.register_threat(pos, radius, delay)
	get_tree().create_timer(delay).timeout.connect(_zone_land.bind(pos, radius, dmg, element))


func _zone_land(pos: Vector3, radius: float, dmg: float, element: Enemy.Kind) -> void:
	if dead or not is_inside_tree() or not is_instance_valid(player):
		return
	var col := element_color(element)
	match element:
		Enemy.Kind.ELECTRO:
			Fx.lightning(pos + Vector3.UP * 30.0, pos, col, 0.2, 1.2, 0.25)
			Sfx.play(&"bolt", 0.0, 0.8)
		Enemy.Kind.CRYO:
			Fx.burst(pos, col, 24, 9.0, 0.2, 0.7, Vector3.UP, 30.0, -16.0)
			Sfx.play(&"catch", -2.0, 0.5)
		Enemy.Kind.PYRO:
			Fx.burst(pos, col, 30, 10.0, 0.18, 0.6, Vector3.UP, 60.0, 0.0)
			Sfx.play(&"boom", -4.0, 1.3)
		_:
			Sfx.play(&"push", -2.0, 0.9)
	Fx.sphere_flash(pos + Vector3.UP * 0.3, radius * 0.6, col, 0.25)
	Fx.ring(pos + Vector3.UP * 0.1, radius, col, 0.3)
	var to := player.global_position - pos
	if Vector2(to.x, to.z).length() <= radius + 0.3 and absf(to.y) < 3.5:
		var away := Vector3(to.x, 0, to.z).normalized()
		player.take_hit(dmg * dmg_mult, away * 6.0 + Vector3.UP * 5.0)
		match element:
			Enemy.Kind.PYRO:
				player.apply_burn(3.0)
			Enemy.Kind.CRYO:
				player.apply_chill(0.6)
			Enemy.Kind.ELECTRO:
				player.apply_stun(0.6)


# --- Riot Captain ----------------------------------------------------------------------

func _captain(delta: float, d: float, dir: Vector3) -> void:
	if _mode == &"charge":
		_update_charge(delta)
		return
	_face(dir, delta)
	rig.aiming = d < 30.0
	if _windup >= 0.0:
		_windup -= delta
		_move_ground(Vector3.ZERO, 0.0, delta)
		if _mode == &"charge_windup":
			_charge_dir = Vector3(player.global_position.x - global_position.x, 0, player.global_position.z - global_position.z).normalized()
		if _windup < 0.0:
			_captain_attack()
		return
	_strafe_move(delta, d, dir, 6.0, 14.0)
	if _attack_cd > 0.0:
		return
	_cycle += 1
	var pick := _cycle % 3
	if d > 20.0:
		pick = 1
	match pick:
		0:
			_mode = &"shotgun"
			_windup_total = 0.55
			rig.play(&"shoot", 0.8)
		1:
			_mode = &"grenade"
			_windup_total = 0.6
			rig.play(&"cast", 0.8)
		2:
			_mode = &"charge_windup"
			_windup_total = 0.9 if not _enraged() else 0.65
			rig.play(&"cast", 1.0)
			Fx.ring(global_position + Vector3.UP * 0.1, 3.0, Color(1, 0.3, 0.2), 0.8)
			Sfx.play(&"lift", -2.0, 0.6)
	_windup = _windup_total
	_attack_cd = randf_range(1.6, 2.4) * rate_mult * (0.75 if _enraged() else 1.0)


func _captain_attack() -> void:
	match _mode:
		&"shotgun":
			for i in 7:
				_fire_bullet(0.13, 5.0)
			Sfx.play(&"shot", 0.0, 0.6)
			Fx.shake(0.1)
			_mode = &""
		&"grenade":
			var count := 2 if _enraged() else 1
			for i in count:
				var target := player.global_position + player.velocity * 0.6 + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3)) * i
				_lob_grenade(target)
			_mode = &""
		&"charge_windup":
			_mode = &"charge"
			_mode_time = 0.0
			rig.aiming = false
			Sfx.play(&"whoosh", 2.0, 0.5)


func _lob_grenade(target: Vector3) -> void:
	var origin := rig.hand_r.global_position
	var flat := Vector3(target.x - origin.x, 0, target.z - origin.z)
	var t := clampf(flat.length() / 16.0, 0.6, 1.6)
	var vel := flat / t
	vel.y = (target.y - origin.y) / t + 0.5 * 18.0 * t
	var p := Projectile.spawn(get_parent(), origin, vel, 16.0 * dmg_mult, Projectile.Kind.GRENADE, true, 9.0)
	p.shooter = self
	p.life = t + 0.05
	Fx.telegraph(target, 4.0, Color(1, 0.3, 0.2), t)
	Sfx.play(&"whoosh", -4.0, 1.2)


func _update_charge(delta: float) -> void:
	_mode_time += delta
	rig.rotation.y = atan2(-_charge_dir.x, -_charge_dir.z)
	velocity.x = _charge_dir.x * 21.0
	velocity.z = _charge_dir.z * 21.0
	velocity.y = -1.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	rig.move_speed = 21.0
	if int(_mode_time * 20.0) % 2 == 0:
		Fx.dust(global_position, 3, 3.0)
	if player.global_position.distance_to(global_position) < 2.4:
		player.take_hit(20.0 * dmg_mult, _charge_dir * 16.0 + Vector3.UP * 8.0)
		Fx.shake(0.4)
		Sfx.play(&"hit", 2.0, 0.6)
		_mode = &""
		velocity = Vector3.ZERO
		return
	for i in get_slide_collision_count():
		var n := get_slide_collision(i).get_normal()
		if n.y < 0.5 and n.dot(_charge_dir) < -0.6 and _mode_time > 0.15:
			_mode = &""
			velocity = -_charge_dir * 4.0
			stun_time = 2.5
			rig.flash(Color(1, 0.95, 0.4), 3.0)
			Fx.dust(global_position + _charge_dir, 24, 8.0)
			Fx.shake(0.5)
			Sfx.play(&"boom", 0.0, 1.0)
			Progress.register_combo("BULLFIGHTER", 30)
			Progress.toast("The Captain is dazed. Hit him now!")
			return
	if _mode_time > 1.6:
		_mode = &""


# --- Elemental Master / The Echo -----------------------------------------------------------

func _caster(delta: float, d: float, dir: Vector3) -> void:
	_face(dir, delta)
	var col := element_color(kind) if kind != Enemy.Kind.ESPER else rig.glow_color
	_special_cd -= delta
	_nova_cd -= delta
	_blink_cd -= delta
	if _burst_left > 0:
		_burst_timer -= delta
		_move_ground(Vector3.ZERO, 0.0, delta)
		if _burst_timer <= 0.0:
			_burst_timer = 0.22 if kind != Enemy.Kind.ELECTRO else 0.4
			_burst_left -= 1
			_barrage_shot()
		return
	if _windup >= 0.0:
		_windup -= delta
		_move_ground(Vector3.ZERO, 0.0, delta)
		rig.set_glow(col, 2.0 * (1.0 - _windup / _windup_total))
		if _windup < 0.0:
			rig.set_glow(col, 0.6)
			_caster_attack()
		return
	if variant == Variant.ECHO and _blink_cd <= 0.0 and (d > 22.0 or d < 4.0):
		_blink(dir, d)
		return
	_strafe_move(delta, d, dir, 9.0, 18.0)
	if d < 9.0 and _nova_cd <= 0.0:
		_mode = &"nova"
		_nova_cd = 6.0 * rate_mult
		_windup_total = 1.0
		_windup = _windup_total
		Fx.telegraph(global_position, 8.0, col, 1.0)
		rig.play(&"lift", 1.3)
		return
	if _special_cd <= 0.0:
		_mode = &"special"
		_special_cd = randf_range(8.0, 10.0) * rate_mult
		_windup_total = 0.6
		_windup = _windup_total
		rig.play(&"lift", 1.0)
		Sfx.play(&"lift", -2.0, 0.8)
		return
	if _attack_cd <= 0.0 and _has_los():
		_burst_left = 4 if not _enraged() else 6
		if kind == Enemy.Kind.ELECTRO:
			_burst_left = 3 if not _enraged() else 4
		_burst_timer = 0.3
		_attack_cd = randf_range(2.2, 3.0) * rate_mult
		rig.play(&"cast", 1.2)


func _barrage_shot() -> void:
	var origin := rig.hand_r.global_position
	var lead := player.chest() + player.velocity * randf_range(0.0, 0.3)
	var aim := (lead - origin).normalized()
	match kind:
		Enemy.Kind.ELECTRO:
			Fx.lightning(origin, player.chest(), Color(1, 0.9, 0.3, 0.3), 0.02, 0.1, 0.2)
			get_tree().create_timer(0.25).timeout.connect(func() -> void:
				if not dead and is_instance_valid(player):
					_electro_strike(rig.hand_r.global_position, lead, 12.0 * dmg_mult, 0.3))
		Enemy.Kind.CRYO:
			for i in 3:
				var spread := aim.cross(Vector3.UP).normalized() * (i - 1) * 0.06
				var p := Projectile.spawn(get_parent(), origin, (aim + spread).normalized() * 38.0, 6.0 * dmg_mult, Projectile.Kind.ICE, true, 1.0)
				p.shooter = self
			Sfx.play(&"catch", -4.0, 1.4)
		Enemy.Kind.PYRO:
			var p := Projectile.spawn(get_parent(), origin, aim * 26.0, 12.0 * dmg_mult, Projectile.Kind.FIRE, true, 7.0)
			p.shooter = self
			Sfx.play(&"whoosh", -3.0, 0.6)
		_:
			var p := Projectile.spawn(get_parent(), origin, aim * 28.0, 13.0 * dmg_mult, Projectile.Kind.BOLT, true, 11.0)
			p.shooter = self
			Sfx.play(&"bolt", -3.0)


func _caster_attack() -> void:
	match _mode:
		&"nova":
			_zone_land(global_position, 8.0, 22.0, kind)
			Fx.shake(0.35)
		&"special":
			_special()
	_mode = &""


func _special() -> void:
	var p := player.global_position
	match kind:
		Enemy.Kind.PYRO:
			Progress.toast("FIRE RAIN! Keep moving!")
			for i in 7:
				var off := Vector3(randf_range(-7, 7), 0, randf_range(-7, 7)) if i > 0 else Vector3.ZERO
				_zone_strike(p + off, 3.0, 1.0 + i * 0.12, 15.0, kind)
		Enemy.Kind.CRYO:
			Progress.toast("ICE PRISON! Get out of the circle!")
			_zone_strike(p, 3.2, 0.9, 10.0, kind)
			get_tree().create_timer(0.9).timeout.connect(_ice_prison.bind(p))
		Enemy.Kind.ELECTRO:
			Progress.toast("LIGHTNING STORM!")
			for i in 8:
				get_tree().create_timer(i * 0.3).timeout.connect(func() -> void:
					if not dead and is_instance_valid(player):
						_zone_strike(player.global_position + player.velocity * 0.4, 2.6, 0.6, 14.0, kind))
		_:
			Progress.toast("THE ECHO hurls the street at you!")
			for i in 5:
				var a := TAU * i / 5.0
				_zone_strike(p + Vector3(cos(a), 0, sin(a)) * 4.0, 2.8, 0.8 + i * 0.1, 16.0, kind)
			_zone_strike(p, 3.0, 1.4, 20.0, kind)


func _ice_prison(pos: Vector3) -> void:
	if dead or not is_instance_valid(player):
		return
	var to := player.global_position - pos
	if Vector2(to.x, to.z).length() > 3.5:
		return
	player.apply_chill(1.0)
	player.apply_stun(1.4)
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(1.4, 2.4, 1.4)
	mi.mesh = b
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.7, 0.92, 1.0, 0.5)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = Color(0.5, 0.8, 1.0)
	m.emission_energy_multiplier = 0.4
	mi.material_override = m
	player.add_child(mi)
	mi.position = Vector3(0, 1.1, 0)
	get_tree().create_timer(1.4).timeout.connect(func() -> void:
		if is_instance_valid(mi):
			Fx.burst(mi.global_position, Projectile.ICE_COLOR, 20, 6.0, 0.15, 0.5)
			mi.queue_free())


func _blink(dir: Vector3, d: float) -> void:
	_blink_cd = randf_range(4.0, 6.0) * rate_mult
	var side := dir.cross(Vector3.UP) * (1.0 if randf() > 0.5 else -1.0)
	var target := player.global_position - dir * 10.0 + side * 5.0 if d > 22.0 else global_position - dir * 9.0 + side * 6.0
	target.y = global_position.y + 0.5
	var q := PhysicsRayQueryParameters3D.create(tk_center(), target + Vector3.UP * 1.6, 1)
	if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		_blink_cd = 1.0
		return
	var col := rig.glow_color
	Fx.burst(tk_center(), col, 20, 6.0, 0.12, 0.4)
	Fx.lightning(tk_center(), target + Vector3.UP * 1.6, col, 0.06, 0.4, 0.2)
	global_position = target
	velocity = Vector3.ZERO
	Fx.sphere_flash(tk_center(), 1.8, col, 0.25)
	Sfx.play(&"whoosh", -2.0, 1.6)
