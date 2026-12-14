extends Node
## Test des objectifs à protéger, du ciblage des ennemis et de la fin de partie
## (GameState, écran de fin).
##   Godot_console.exe --headless --path . res://tools/tests/test_objectifs.tscn
## Code de sortie 0 = tout est bon.

const MAIN := preload("res://scenes/main.tscn")
const BANC := preload("res://tools/tests/banc.gd")
const MELEE := preload("res://scenes/enemy_melee.tscn")
const BULLET := preload("res://scenes/bullet.tscn")

var _fails := 0
var _main: Node = null
var hz := 60.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # le test continue si le jeu se met en pause
	hz = float(Engine.physics_ticks_per_second)
	await _objectifs_et_ciblage()
	await _defaite_robot()
	await _victoire()
	print("TEST OBJECTIFS : ", "OK" if _fails == 0 else "%d échec(s)" % _fails)
	get_tree().quit(1 if _fails else 0)


func _objectifs_et_ciblage() -> void:
	await _new_main()
	var player: Node3D = _main.get_node("Player")
	var objs: Array = get_tree().get_nodes_in_group("objectives")
	var game: GameState = _main.get_node("GameState")

	# --- Les objectifs ---
	var ok := objs.size() == 3
	var desc := []
	for o: Objective in objs:
		desc.append("%s %d PV r %.1f m" % [o.display_name, o.health.hp, o.radius])
		var hb := o.get_node("Hurtbox") as Area3D
		ok = ok and o.health.hp == 300.0 and o.radius > 1.0 and o.radius < 12.0 \
				and hb.collision_layer == CollisionLayers.OBJECTIFS \
				and o.global_position.distance_to(o._building.global_position) < 0.01
	_check(ok, "3 objectifs posés sur leurs bâtiments, 300 PV chacun (%s)" % ", ".join(desc))
	var b := BULLET.instantiate()
	_check(b.collision_mask & CollisionLayers.OBJECTIFS == 0, "les balles du joueur ne touchent pas les objectifs")
	b.free()

	# --- Points d'apparition loin de la base ---
	var wm: WaveManager = _main.get_node("WaveManager")
	var near := 0
	for i in 60:
		var p := wm._pick_point(-1)
		for o: Objective in objs:
			if p.global_position.distance_to(o.global_position) < wm.min_objective_distance:
				near += 1
	_check(near == 0, "les ennemis n'apparaissent jamais à moins de %d m d'un objectif" % int(wm.min_objective_distance))

	# --- Un Mêlée loin du joueur attaque l'objectif le plus proche ---
	var dome: Objective = _main.get_node("Objectifs/Dome")
	var m1 := _spawn_beyond(dome, player, 30.0)
	await _frames(3)
	_check(m1.target == dome, "loin du joueur, le Mêlée vise l'objectif le plus proche (%s)" % _name(m1.target))
	var hp0 := dome.health.hp
	var hit_t := -1.0
	var alert := false
	for i in int(hz * 15):
		await get_tree().physics_frame
		if dome.health.hp < hp0:
			hit_t = i / hz
			alert = dome.alert_left > 0.0
			break
	_check(hit_t > 0.0 and is_equal_approx(hp0 - dome.health.hp, 10.0),
		"il atteint le dôme et le frappe : -10 PV après %.1f s (PV %d)" % [hit_t, dome.health.hp])
	_check(alert, "le dôme touché déclenche l'alerte du HUD")
	m1.queue_free()
	for name in ["Habitat", "Antenne"]:
		var o: Objective = _main.get_node("Objectifs/" + name)
		var m := await _spawn_around(o, 20.0)
		var h0 := o.health.hp
		var t_hit := -1.0
		for i in int(hz * 15):
			await get_tree().physics_frame
			if o.health.hp < h0:
				t_hit = i / hz
				break
		_check(m.target == o and t_hit > 0.0, "un Mêlée à 20 m du bord frappe aussi %s (%.1f s)" % [o.display_name, t_hit])
		m.queue_free()
		o.health.heal(1000.0)

	# --- Agro : un joueur proche attire le Mêlée ---
	var m2 := _spawn_ahead(player, 10.0)
	await _frames(3)
	_check(m2.target == player, "à 10 m du joueur (agro 12 m), il vise le joueur (%s)" % _name(m2.target))
	m2.queue_free()

	# --- Agro : un joueur qui le touche l'attire, même de loin ---
	var m3 := _spawn_ahead(player, 22.0)
	await _frames(3)
	var before := _name(m3.target)
	m3.get_node("Health").take_damage(1.0, player)
	await _frames(int(hz * 0.6))
	_check(before != "Player" and m3.target == player,
		"à 22 m il vise un objectif (%s) ; touché par le joueur, il le poursuit" % before)
	m3._aggro_left = 0.0
	_check(m3.find_target() is Objective, "l'agro finie, à plus de 12 m il retourne vers un objectif")
	m3.queue_free()

	# --- Objectif détruit : les ennemis changent de cible ---
	var m4 := _spawn_beyond(dome, player, 30.0)
	await _frames(3)
	dome.health.take_damage(1000.0)
	await _frames(int(hz * 0.6))
	_check(dome.is_destroyed() and m4.target is Objective and m4.target != dome,
		"le dôme détruit, le Mêlée passe à un autre objectif (%s)" % _name(m4.target))
	_check(not (dome.get_node("Hurtbox") as Area3D).monitorable, "un objectif détruit ne reçoit plus de coups")
	_check(game.state == GameState.State.EN_COURS and game.objectives_left() == 2,
		"il reste 2 objectifs : la partie continue")
	m4.queue_free()

	# --- Tous détruits : défaite ---
	for o: Objective in objs:
		o.health.take_damage(1000.0)
	await _frames(2)
	var fin := _main.get_node("HUDFin/Fin") as Control
	_check(game.state == GameState.State.DEFAITE and game.reason == "La base est détruite.",
		"tous les objectifs détruits : défaite (%s)" % game.reason)
	_check(fin.visible and fin._title.text == "DÉFAITE", "l'écran de fin s'affiche : %s" % fin._title.text)
	_check(not wm.is_physics_processing(), "plus de vagues après la fin")


func _defaite_robot() -> void:
	await _new_main()
	var game: GameState = _main.get_node("GameState")
	game.pause_on_end = true
	game.pause_delay = 0.3
	var player: Node3D = _main.get_node("Player")
	player.get_node("Health").take_damage(1000.0)
	await _frames(2)
	_check(game.state == GameState.State.DEFAITE and game.reason == "Le robot est détruit.",
		"le robot meurt : défaite (%s)" % game.reason)
	await _frames(int(hz * 0.6))
	_check(get_tree().paused, "le jeu se met en pause peu après la fin")
	get_tree().paused = false


func _victoire() -> void:
	await _new_main()
	var game: GameState = _main.get_node("GameState")
	var wm: WaveManager = _main.get_node("WaveManager")
	var g := WaveGroup.new()
	g.enemy = MELEE
	g.count = 1
	var w := WaveData.new()
	w.groups = [g]
	wm.waves = [w]
	wm.start(0.1)
	await _frames(int(hz * 0.5))
	for e in get_tree().get_nodes_in_group("enemies"):
		e.get_node("Health").take_damage(1000.0)
	await _frames(3)
	var fin := _main.get_node("HUDFin/Fin") as Control
	_check(game.state == GameState.State.VICTOIRE and fin.visible and fin._title.text == "VICTOIRE",
		"dernière vague repoussée : victoire (%s)" % game.reason)


## Nouvelle partie (avec objectifs, sans vagues automatiques).
func _new_main() -> void:
	if _main:
		_main.queue_free()
		await _frames(2)
	_main = MAIN.instantiate()
	BANC.prepare(_main, false, true)
	add_child(_main)
	await _frames(10)


## Un Mêlée posé à `dist` m de l'objectif, du côté opposé au joueur.
func _spawn_beyond(o: Objective, player: Node3D, dist: float) -> EnemyBase:
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	var c := planet.global_position
	var uo := (o.global_position - c).normalized()
	var up := (player.global_position - c).normalized()
	var axis := up.cross(uo).normalized()
	var r := o.global_position.distance_to(c) + 2.5
	var dir := uo.rotated(axis, dist / r)
	return _spawn(c + dir * r, o.global_position)


## Un Mêlée posé à `dist` m devant le joueur, tourné vers lui.
func _spawn_ahead(player: Node3D, dist: float) -> EnemyBase:
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	var c := planet.global_position
	var up: Vector3 = player.get_up()
	var fwd: Vector3 = -player.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var axis := up.cross(fwd).normalized()
	var r := player.global_position.distance_to(c) + 2.0
	return _spawn(c + up.rotated(axis, dist / r) * r, player.global_position)


func _spawn(pos: Vector3, look_at_point: Vector3) -> EnemyBase:
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	var dir := (pos - planet.global_position).normalized()
	var m := MELEE.instantiate() as EnemyBase
	m.data = m.data.duplicate()
	m.data.speed_variation = 0.0
	var look := look_at_point - pos
	look -= dir * look.dot(dir)
	m.transform = Transform3D(Basis.looking_at(look.normalized(), dir), pos)
	_main.add_child(m)
	return m


func _name(n: Node) -> String:
	if n == null or not is_instance_valid(n):
		return "aucune"
	return n.display_name if n is Objective else String(n.name)


func _check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  ÉCHEC ") + what)
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Un Mêlée à `gap` m du bord de l'objectif, du premier côté (sur 8) d'où
## c'est bien cet objectif qu'il vise (les bâtiments de la base sont proches).
func _spawn_around(o: Objective, gap: float) -> EnemyBase:
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	var c := planet.global_position
	var uo := (o.global_position - c).normalized()
	var r := o.global_position.distance_to(c) + 2.5
	var side := uo.cross(Vector3.RIGHT).normalized()
	var m: EnemyBase = null
	for k in 8:
		var axis := side.rotated(uo, TAU * k / 8.0)
		var dir := uo.rotated(axis, (o.radius + gap) / r)
		m = _spawn(c + dir * r, o.global_position)
		await _frames(2)
		if m.target == o:
			return m
		m.free()
	return _spawn(c + uo.rotated(side, (o.radius + gap) / r) * r, o.global_position)
