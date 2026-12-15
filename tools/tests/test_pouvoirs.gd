extends Node
## Test des pouvoirs (étape 5) : jauge d'énergie commune, bouclier, trace
## brûlante, sprint offensif.
##   Godot_console.exe --headless --path . res://tools/tests/test_pouvoirs.tscn
## Code de sortie 0 = tout est bon.

const MAIN := preload("res://scenes/main.tscn")
const BANC := preload("res://tools/tests/banc.gd")
const TIREUR := preload("res://scenes/enemy_tireur.tscn")
const SPRAY := preload("res://scenes/enemy_spray.tscn")
const MELEE := preload("res://scenes/enemy_melee.tscn")
const ZONE := preload("res://scenes/aoe_zone.tscn")

var _fails := 0
var _main: Node
var _player: Node3D
var _php: Health
var _energy: Energy
var _shield: Ability
var _trail: Ability
var _hz := 60.0


func _ready() -> void:
	_hz = float(Engine.physics_ticks_per_second)
	_main = MAIN.instantiate()
	BANC.prepare(_main, false)
	add_child(_main)
	await _frames(10)
	_player = _main.get_node("Player")
	_php = _player.get_node("Health")
	_energy = _player.get_node("Energie")
	_shield = _player.get_node("Pouvoirs/Bouclier")
	_trail = _player.get_node("Pouvoirs/TraceBrulante")
	await _energie()
	await _bouclier()
	await _trace()
	await _sprint()
	await _equipement()
	print("TEST POUVOIRS : ", "OK" if _fails == 0 else "%d échec(s)" % _fails)
	get_tree().quit(1 if _fails else 0)


# --- Jauge commune ----------------------------------------------------------

func _energie() -> void:
	_energy.value = 1.0
	await _tap("shield")
	_check(_shield.is_active() and absf(_energy.value - (1.0 - _shield.energy_cost)) < 0.01,
		"E : le bouclier s'active et coûte %d %% de la jauge (reste %.2f)" % [roundi(_shield.energy_cost * 100.0), _energy.value])
	Input.action_press("forward")
	await _tap("sprint")
	var expected: float = 1.0 - _shield.energy_cost - _player.sprint_energy_cost
	_check(_player.is_sprinting() and absf(_energy.value - expected) < 0.01,
		"le sprint puise dans la même jauge (reste %.2f)" % _energy.value)
	Input.action_release("forward")
	var bar = _player.get_node("HUD/Energie")
	bar._flash = 0.0
	await _tap("burn_trail")
	_check(not _trail.is_active() and bar._flash > 0.0 and absf(_energy.value - expected) < 0.02,
		"F : la trace est refusée sans assez d'énergie (%d %% demandés), la barre clignote" % roundi(_trail.energy_cost * 100.0))
	_shield.stop()
	await _frames(int(_hz * 0.6))
	_energy.value = 1.0


# --- Bouclier ---------------------------------------------------------------

func _bouclier() -> void:
	_php.hp = _php.max_hp
	var hb_body := _player.get_node("Pouvoirs/Bouclier")
	# Un Tireur et un Mêlée attaquent pendant le bouclier.
	var t := _spawn(TIREUR, 18.0, -4.0)
	var m := _spawn(MELEE, 10.0, 2.0)
	await _frames(2)
	_shield.try_activate()
	var bubble: Node3D = _player.get_node("Bulle")
	_check(bubble.visible and _php.invulnerable, "le bouclier montre une bulle et rend le robot invulnérable")
	var shots := 0
	var max_d := 0.0
	var touched := false
	var killed := {"n": 0}  # détruits loin du robot (par la bulle, pas par sa Hurtbox)
	var t0_shots := {}
	for i in int(_hz * _shield.duration - 2):
		await get_tree().physics_frame
		for b in get_tree().get_nodes_in_group("enemy_projectiles"):
			if not t0_shots.has(b):
				t0_shots[b] = true
				shots += 1
				# Les lambdas copient les variables locales : on compte dans un dictionnaire.
				b.tree_exiting.connect(func():
					if b.global_position.distance_to(_player.global_position) > 1.6:
						killed["n"] += 1)
		if is_instance_valid(m):
			var d := m.global_position.distance_to(_player.global_position)
			if d < hb_body.radius + hb_body.enemy_margin:
				touched = true
			if touched:
				max_d = maxf(max_d, d)
	_check(_php.hp == _php.max_hp, "sous le bouclier : ni la charge du Mêlée ni les projectiles ne blessent (PV %d)" % int(_php.hp))
	_check(shots > 0 and killed["n"] == shots,
		"les projectiles ennemis sont détruits en entrant dans la bulle (%d / %d)" % [killed["n"], shots])
	_check(touched and max_d >= hb_body.radius + 2.0, "le Mêlée qui touche la bulle est repoussé (jusqu'à %.1f m)" % max_d)
	await _frames(4)
	_check(not _shield.is_active() and not bubble.visible and not _php.invulnerable,
		"après %.1f s, la bulle disparaît et le robot redevient vulnérable" % _shield.duration)
	t.queue_free()
	m.queue_free()
	await _frames(2)
	# Zone AOE : sans effet sous le bouclier, 25 dégâts sans.
	for on in [true, false]:
		_php.hp = _php.max_hp
		if on:
			_energy.value = 1.0
			_shield.try_activate()
		var z := ZONE.instantiate()
		z.delay = 0.2
		z.damage = 25.0
		_main.add_child(z)
		z.place(_player.planet, _player.global_position)
		await _frames(int(_hz * 0.4))
		if on:
			_check(_php.hp == _php.max_hp, "une zone AOE qui explose sous la bulle ne blesse pas")
			_shield.stop()
		else:
			_check(_php.hp == _php.max_hp - 25.0, "(témoin) sans bouclier, la même zone fait 25 dégâts")
	_php.hp = _php.max_hp


# --- Trace brûlante ---------------------------------------------------------

func _trace() -> void:
	_energy.value = 1.0
	var start := _player.global_position
	Input.action_press("forward")
	await _tap("burn_trail")
	_check(_trail.is_active() and absf(_energy.value - (1.0 - _trail.energy_cost)) < 0.02,
		"F : la trace s'active et coûte %d %% de la jauge" % roundi(_trail.energy_cost * 100.0))
	var trail: Node3D = _main.get_node("TraceBrulante")
	await _frames(int(_hz * (_trail.duration - 0.1)))
	var walked := start.distance_to(_player.global_position)
	var n: int = trail.patch_count()
	_check(n >= walked * 0.7 / _trail.spacing,
		"en roulant %.0f m, le robot laisse %d flammes au sol" % [walked, n])
	Input.action_release("forward")
	await _frames(10)
	_check(not _trail.is_active(), "la trace s'arrête après %.0f s" % _trail.duration)
	# Ennemis posés sur la traînée et à côté (immobiles).
	var first: Vector3 = trail._patches[trail._patches.size() - 1][0]
	var on_trail := _spawn_at(SPRAY, first)
	var off := _spawn(SPRAY, 0.0, 8.0)
	on_trail.set_physics_process(false)
	off.set_physics_process(false)
	var h_on: Health = on_trail.get_node("Health")
	var h_off: Health = off.get_node("Health")
	await _frames(int(_hz * 0.5))
	var lost := h_on.max_hp - h_on.hp
	_check(lost >= 1.0 and lost <= 3.0, "un ennemi sur la traînée brûle : -%.0f PV en 0,5 s (%d PV/s)" % [lost, int(_trail.damage_per_second)])
	_check(h_off.hp == h_off.max_hp, "un ennemi à 8 m de la traînée n'est pas touché")
	_check(on_trail.find_target() == _player, "l'ennemi brûlé se tourne vers le robot (agro)")
	on_trail.queue_free()
	off.queue_free()
	await _frames(int(_hz * (_trail.patch_lifetime + 0.2)))
	_check(not is_instance_valid(trail), "la traînée s'éteint %.1f s après la dernière flamme" % _trail.patch_lifetime)


# --- Sprint offensif ----------------------------------------------------------

func _sprint() -> void:
	_php.hp = _php.max_hp
	# Mêlée (3 PV) : tué d'un sprint.
	_energy.value = 1.0
	var m := _spawn(MELEE, 10.0, 0.0)
	await _frames(2)
	Input.action_press("forward")
	await _tap("sprint")
	await _frames(int(_hz * 0.6))
	_check(not is_instance_valid(m) or m.is_queued_for_deletion(), "un sprint à travers un Mêlée le tue (3 dégâts)")
	Input.action_release("forward")
	await _frames(int(_hz * 0.5))

	# Spray (6 PV) : blessé, éjecté sur le côté, le robot passe au travers.
	_energy.value = 1.0
	var s := _spawn(SPRAY, 6.0, 0.5)  # le sprint fait ~10 m : le Spray est sur le trajet
	var hs: Health = s.get_node("Health")
	await _frames(2)
	var fwd: Vector3 = -_player.global_basis.z
	var s0 := s.global_position
	Input.action_press("forward")
	await _tap("sprint")
	await _frames(int(_hz * 0.6))
	Input.action_release("forward")
	var past: float = (_player.global_position - s.global_position).dot(fwd)
	var up: Vector3 = _player.get_up()
	var right := fwd.cross(up).normalized()
	var side := absf((s.global_position - s0).dot(right))
	_check(hs.hp == hs.max_hp - 3.0, "un Spray traversé prend 3 dégâts (PV %d / %d)" % [int(hs.hp), int(hs.max_hp)])
	_check(past > 1.0, "le robot passe à travers au lieu de s'y cogner (%.1f m au-delà)" % past)
	_check(side >= 2.0, "le Spray est éjecté sur le côté (%.1f m)" % side)
	_check(_php.hp == _php.max_hp, "le robot ne perd rien en traversant (PV %d)" % int(_php.hp))
	await _frames(int(_hz * 0.5))
	_check(_player.get_collision_exceptions().is_empty(), "après le sprint, le robot se cogne de nouveau aux ennemis")

	# Témoin : en marchant contre le Spray, aucun dégât.
	s.global_transform = _ahead_transform(2.5, 0.0)
	s.set_physics_process(false)
	var hp_before := hs.hp
	Input.action_press("forward")
	await _frames(int(_hz * 1.0))
	Input.action_release("forward")
	_check(hs.hp == hp_before, "(témoin) en marchant contre un ennemi, pas de dégât")
	s.queue_free()

	# Deux sprints de suite avec un ennemi qui survit (loin) : un seul branchement
	# de son signal pendant le sprint, aucun après (erreur « already connected »).
	var impact := _player.get_node("Pouvoirs/SprintOffensif")
	var far := _spawn(MELEE, 40.0, 25.0)
	var during := []
	var after := []
	Input.action_press("forward")
	for k in 2:
		_energy.value = 1.0
		await _tap("sprint")
		await _frames(3)
		during.append(_links(far, impact))
		await _frames(int(_hz * 0.8))
		after.append(_links(far, impact))
	Input.action_release("forward")
	_check(during == [1, 1] and after == [0, 0],
		"deux sprints de suite : un ennemi survivant est branché une fois pendant, plus après (%s / %s)" % [during, after])
	far.queue_free()


# --- Panneau d'équipement -------------------------------------------------

func _equipement() -> void:
	# Une nouvelle partie, cette fois avec le panneau. Le test tourne pendant la
	# pause ; la partie, non.
	_main.queue_free()
	await _frames(3)
	process_mode = Node.PROCESS_MODE_ALWAYS
	var main := MAIN.instantiate()
	BANC.prepare(main, false, false, true)
	main.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(main)
	_main = main
	await _frames(5)
	var panel := main.get_node("HUDEquipement/Equipement")
	_player = main.get_node("Player")
	var pw := _player.get_node("Pouvoirs")
	_check(panel.visible and get_tree().paused and panel.selected_id() == "Bouclier",
		"avant la partie : le panneau s'affiche, le jeu est en pause, Bouclier présélectionné")
	var p0 := _player.global_position
	Input.action_press("forward")
	await _frames(30)
	Input.action_release("forward")
	_check(_player.global_position.distance_to(p0) < 0.01, "pendant le choix, le robot ne bouge pas")
	_key(KEY_2)
	await _frames(2)
	_check(panel.selected_id() == "TraceBrulante" and panel.visible, "la touche 2 sélectionne la Trace sans lancer")
	_key(KEY_ENTER)
	await _frames(2)
	_check(not panel.visible and not get_tree().paused, "Entrée lance la partie (panneau caché, plus de pause)")
	_check(pw.get_node("TraceBrulante").enabled and not pw.get_node("Bouclier").enabled
			and not pw.get_node("SprintOffensif").enabled,
		"seule la Trace est équipée (Bouclier et Sprint offensif désactivés)")
	var bar := _player.get_node("HUD/Energie")
	var names := []
	if bar:
		for m in bar._markers():
			names.append(m[1])
	_check(names == ["Sprint", "Trace"], "la barre d'énergie n'affiche que le sprint et la Trace (%s)" % [names])
	var e: Energy = _player.get_node("Energie")
	e.value = 1.0
	await _tap("shield")
	_check(not pw.get_node("Bouclier").is_active() and e.value > 0.99, "E ne fait rien (bouclier non équipé)")
	await _tap("burn_trail")
	_check(pw.get_node("TraceBrulante").is_active(), "F active la Trace")
	await _frames(200)
	# Sprint sans le Sprint offensif : il cogne le Mêlée au lieu de le blesser.
	e.value = 1.0
	var m := _spawn(MELEE, 10.0)
	var hm: Health = m.get_node("Health")
	await _frames(2)
	var hp0 := hm.hp
	Input.action_press("forward")
	await _tap("sprint")
	await _frames(int(_hz * 0.6))
	Input.action_release("forward")
	_check(hm.hp == hp0, "sans Sprint offensif, le sprint ne blesse pas (PV %d / %d)" % [hm.hp, hp0])
	m.queue_free()
	# Rejouer : une nouvelle partie présélectionne le dernier choix.
	main.queue_free()
	await _frames(3)
	var again := MAIN.instantiate()
	BANC.prepare(again, false, false, true)
	again.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(again)
	_main = again
	await _frames(3)
	var panel2 := again.get_node("HUDEquipement/Equipement")
	_check(panel2.selected_id() == "TraceBrulante", "en rejouant, le dernier choix (Trace) est présélectionné")
	panel2.choose("SprintOffensif")
	var pw2 := again.get_node("Player/Pouvoirs")
	_check(pw2.get_node("SprintOffensif").enabled and not pw2.get_node("TraceBrulante").enabled
			and not get_tree().paused, "choisir le Sprint offensif l'équipe seul et lance la partie")


func _key(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)
	var up := ev.duplicate()
	up.pressed = false
	Input.parse_input_event(up)


# --- Outils -----------------------------------------------------------------

## Branchements du signal tree_exiting de `e` vers le Sprint offensif.
func _links(e: Node, impact: Node) -> int:
	return e.tree_exiting.get_connections().filter(func(c): return c.callable.get_object() == impact).size()


func _tap(action: String) -> void:
	Input.action_press(action)
	await get_tree().physics_frame
	Input.action_release(action)
	await get_tree().physics_frame


func _ahead_transform(dist: float, side: float) -> Transform3D:
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	var up: Vector3 = _player.get_up()
	var fwd: Vector3 = -_player.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var right := fwd.cross(up)
	var r := _player.global_position.distance_to(planet.global_position) + 0.5
	var p := _player.global_position + fwd * dist + right * side
	var dir := (p - planet.global_position).normalized()
	var pos := planet.global_position + dir * r
	var look := _player.global_position - pos
	look -= dir * look.dot(dir)
	if look.length_squared() < 0.01:
		look = -fwd
	return Transform3D(Basis.looking_at(look.normalized(), dir), pos)


func _spawn(scene: PackedScene, dist: float, side := 0.0) -> EnemyBase:
	var e := scene.instantiate() as EnemyBase
	e.data = e.data.duplicate()
	e.data.speed_variation = 0.0
	e.transform = _ahead_transform(dist, side)
	_main.add_child(e)
	return e


func _spawn_at(scene: PackedScene, point: Vector3) -> EnemyBase:
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	var dir := (point - planet.global_position).normalized()
	var e := scene.instantiate() as EnemyBase
	e.data = e.data.duplicate()
	e.transform = Transform3D(Basis.looking_at(dir.cross(Vector3.RIGHT).normalized(), dir), point + dir * 0.8)
	e.snap_to_ground = false
	_main.add_child(e)
	return e


func _check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  ÉCHEC ") + what)
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
