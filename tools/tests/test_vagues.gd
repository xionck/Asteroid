extends Node
## Test des vagues (WaveManager) et de l'ennemi Mêlée.
##   Godot_console.exe --headless --path . res://tools/tests/test_vagues.tscn
## Code de sortie 0 = tout est bon.

const MAIN := preload("res://scenes/main.tscn")
const BANC := preload("res://tools/tests/banc.gd")
const MELEE := preload("res://scenes/enemy_melee.tscn")

var _fails := 0
var _events: Array[String] = []


func _ready() -> void:
	var main := MAIN.instantiate()
	BANC.prepare(main, false)
	add_child(main)
	await _frames(10)
	var player: Node3D = main.get_node("Player")
	var php: Health = player.get_node("Health")
	var hz := float(Engine.physics_ticks_per_second)

	# --- Vagues : 2 vagues courtes (2 puis 1 Mêlée), répit 1 s ---
	var wm: WaveManager = main.get_node("WaveManager")
	wm.waves = [_wave(2), _wave(1)]
	wm.break_time = 1.0
	wm.wave_started.connect(func(i, _n): _events.append("début %d" % i))
	wm.wave_cleared.connect(func(i, _n): _events.append("fin %d" % i))
	wm.all_waves_cleared.connect(func(): _events.append("toutes"))
	wm.start(0.2)
	await _frames(int(hz * 1.0))
	var melees := _melees()
	_check(_events == ["début 0"] and melees.size() == 2, "vague 1 : 2 ennemis apparus (%d, %s)" % [melees.size(), _events])
	var far := true
	for m in melees:
		if m.global_position.distance_to(player.global_position) < wm.min_spawn_distance - wm.spawn_scatter - 1.0:
			far = false
	_check(far, "les ennemis apparaissent loin du joueur (≥ %d m)" % int(wm.min_spawn_distance))
	_check(wm.enemies_left() == 2, "compteur : 2 ennemis restants")
	_kill_all()
	await _frames(3)
	_check(_events.has("fin 0") and wm._waiting, "vague 1 finie quand tous sont morts, puis répit")
	await _frames(int(hz * 1.5))
	_check(_events.has("début 1") and _melees().size() == 1, "vague 2 lancée après le répit")
	_kill_all()
	await _frames(3)
	_check(_events.has("toutes") and wm.finished, "dernière vague finie : fin des vagues")

	# --- Mêlée : approche, annonce, charge, frappe ---
	var m1 := _spawn_ahead(main, player, 25.0)
	var seen := {}
	var hit_t := -1.0
	var t := 0.0
	var hp0 := php.hp
	for i in int(hz * 8):
		await get_tree().physics_frame
		t += 1.0 / hz
		if not is_instance_valid(m1):
			break
		seen[m1.state] = true
		if m1.state == m1.State.ANNONCE and m1._materials.size() > 0 and m1._materials[0].emission_enabled:
			seen["lueur"] = true
		if hit_t < 0.0 and php.hp < hp0:
			hit_t = t
			break
	_check(seen.has(m1.State.APPROCHE) and seen.has(m1.State.ANNONCE) and seen.has(m1.State.CHARGE),
		"le Mêlée approche, s'annonce puis charge")
	_check(seen.has("lueur"), "l'annonce se voit (le corps s'allume)")
	_check(hit_t > 0.0 and is_equal_approx(hp0 - php.hp, 10.0),
		"la charge touche le joueur : -10 PV après %.1f s (PV %s)" % [hit_t, php.hp])
	await _frames(2)
	_check(m1.state == m1.State.RECUPERE, "après la frappe, il récupère (vulnérable)")
	# Récupération : 3 s sans attaquer (il s'écarte du robot) ; puis pas de nouvelle
	# annonce avant 6 s depuis la charge.
	var charge_t := hit_t  # la charge a commencé un peu avant la frappe
	var recup := 0.0
	var d_start := -1.0
	var d_end := 0.0
	var next_annonce := -1.0
	var t2 := hit_t
	var ghost_recup := true
	var max_back := 0.0
	var ghost_at_annonce := true
	for i in int(hz * 9):
		await get_tree().physics_frame
		t2 += 1.0 / hz
		if m1.state == m1.State.RECUPERE:
			recup += 1.0 / hz
			var dh := _flat_distance(m1, player)
			if d_start < 0.0:
				d_start = dh
			d_end = dh
			ghost_recup = ghost_recup and m1.is_ghost()
		else:
			max_back = maxf(max_back, m1.global_position.distance_to(player.global_position))
		if m1.state == m1.State.ANNONCE:
			next_annonce = t2
			ghost_at_annonce = m1.is_ghost()
			break
	_check(absf(recup - m1.recover_time) < 0.1, "après la frappe, il récupère %.1f s sans attaquer" % recup)
	_check(d_start < m1.recover_clear_distance and d_end >= m1.recover_clear_distance - 0.3 \
			and d_end <= m1.recover_clear_distance + 1.5,
		"pendant ce temps, il s'écarte du robot : de %.1f à %.1f m (à plat)" % [d_start, d_end])
	_check(next_annonce < 0.0 or next_annonce - charge_t >= 6.0 - 0.7,
		"il ne réattaque pas avant 6 s (nouvelle annonce %.1f s après la frappe)" % (next_annonce - charge_t))
	_check(next_annonce > 0.0, "il réattaque ensuite")
	_check(ghost_recup, "après la frappe, les autres ennemis le traversent")
	_check(max_back >= m1.retreat_distance - 0.5,
		"après les 3 s, il recule jusqu'à %.1f m du joueur avant de réattaquer" % max_back)
	_check(not ghost_at_annonce, "attaque prête : il bloque de nouveau les autres")
	m1.queue_free()

	# --- Passage libre : un Mêlée qui récupère, posé sur le chemin d'un autre ---
	for ghost in [false, true]:
		await _frames(5)
		var blocker := _spawn_ahead(main, player, 13.0)
		var runner := _spawn_ahead(main, player, 25.0)
		await _frames(1)
		blocker._set_state(blocker.State.RECUPERE)
		blocker.recover_time = 30.0  # reste planté là pendant le test
		blocker._cooldown_left = 60.0 if ghost else 0.0
		var bumped := false
		var reached := false
		for i in int(hz * 4):
			await get_tree().physics_frame
			for k in runner.get_slide_collision_count():
				if runner.get_slide_collision(k).get_collider() == blocker:
					bumped = true
			if runner.state == runner.State.ANNONCE:
				reached = true
				break
		if ghost:
			_check(not bumped and reached,
				"un Mêlée qui récupère ne bloque pas les autres : traversé, l'autre arrive à portée")
		else:
			_check(bumped, "(témoin) avec une attaque prête, il bloque bien les autres")
		blocker.queue_free()
		runner.queue_free()

	# --- Esquive : on se décale de 4 m pendant l'annonce, la charge rate ---
	await _frames(5)
	php.hp = php.max_hp
	var m2 := _spawn_ahead(main, player, 25.0)
	var dodged := false
	for i in int(hz * 8):
		await get_tree().physics_frame
		if m2.state == m2.State.ANNONCE and not dodged \
				and m2._state_time > m2.telegraph_time * m2.telegraph_track_ratio:
			dodged = true
			var up: Vector3 = player.get_up()
			var right: Vector3 = (-player.global_basis.z).cross(up).normalized()
			player.global_position += right * 4.0
		if dodged and m2.state == m2.State.RECUPERE:
			break
	_check(dodged and php.hp == php.max_hp, "un pas de côté de 4 m après que sa visée se fige esquive la charge (PV %s)" % php.hp)

	# --- Le Mêlée meurt en 3 balles (fragile) ---
	var h2: Health = m2.get_node("Health")
	_check(h2.max_hp == 3.0, "le Mêlée a 3 PV")
	m2.queue_free()

	# --- Contournement : un mur de 6 m entre lui et le joueur ---
	await _frames(5)
	var wall := _wall_ahead(main, player, 12.0, Vector3(6, 4, 1.5))
	var m3 := _spawn_ahead(main, player, 25.0)
	var reached := -1.0
	for i in int(hz * 5):
		await get_tree().physics_frame
		if m3.state == m3.State.ANNONCE:
			reached = i / hz
			break
	_check(reached > 0.0, "il contourne un mur de 6 m et atteint le joueur en moins de 5 s (%.1f s)" % reached)
	m3.queue_free()
	wall.queue_free()

	print("TEST VAGUES : ", "OK" if _fails == 0 else "%d échec(s)" % _fails)
	get_tree().quit(1 if _fails else 0)


func _wave(n: int) -> WaveData:
	var g := WaveGroup.new()
	g.enemy = MELEE
	g.count = n
	g.interval = 0.1
	var w := WaveData.new()
	w.groups = [g]
	return w


func _melees() -> Array:
	return get_tree().get_nodes_in_group("enemies").filter(func(e): return e is EnemyBase and not e.is_queued_for_deletion())


func _kill_all() -> void:
	for e in _melees():
		e.get_node("Health").take_damage(1000.0)


## Pose un Mêlée à `dist` m devant le joueur, tourné vers lui.
func _spawn_ahead(main: Node, player: Node3D, dist: float) -> Node:
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	var up: Vector3 = player.get_up()
	var fwd: Vector3 = -player.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var axis := up.cross(fwd).normalized()
	var r := player.global_position.distance_to(planet.global_position) + 2.0
	var dir := up.rotated(axis, dist / r)
	var pos := planet.global_position + dir * r
	var m := MELEE.instantiate()
	m.data = m.data.duplicate()
	m.data.speed_variation = 0.0
	var look := player.global_position - pos
	look -= dir * look.dot(dir)
	m.transform = Transform3D(Basis.looking_at(look.normalized(), dir), pos)
	main.add_child(m)
	return m


## Mur (couche monde) à `dist` m devant le joueur, posé sur le sol, en travers.
func _wall_ahead(main: Node, player: Node3D, dist: float, size: Vector3) -> StaticBody3D:
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	var up: Vector3 = player.get_up()
	var fwd: Vector3 = -player.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var axis := up.cross(fwd).normalized()
	var r := player.global_position.distance_to(planet.global_position)
	var dir := up.rotated(axis, dist / r)
	var look := (fwd - dir * fwd.dot(dir)).normalized()
	var body := StaticBody3D.new()
	body.collision_layer = CollisionLayers.MONDE
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.transform = Transform3D(Basis.looking_at(look, dir), planet.global_position + dir * (r - 1.0 + size.y * 0.5))
	main.add_child(body)
	return body


func _check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  ÉCHEC ") + what)
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Distance à plat (sur le sol) entre deux persos.
func _flat_distance(a: Node3D, b: Node3D) -> float:
	var up: Vector3 = a.get_up()
	var v := b.global_position - a.global_position
	return (v - up * v.dot(up)).length()
