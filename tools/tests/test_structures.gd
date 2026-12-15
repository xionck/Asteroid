extends Node
## Tests des structures ennemies de buff (étape 6, docs/conception.md §5) :
## Générateur de bouclier, Accélérateur, Nid ; chute depuis le ciel, rayons,
## destruction, place près de la base dans une vague.
##   Godot_console.exe --headless --path . res://tools/tests/test_structures.tscn

const MAIN := preload("res://scenes/main.tscn")
const BANC := preload("res://tools/tests/banc.gd")
const MELEE := preload("res://scenes/enemy_melee.tscn")
const TIREUR := preload("res://scenes/enemy_tireur.tscn")
const SPRAY := preload("res://scenes/enemy_spray.tscn")
const BOUCLIER := preload("res://scenes/structure_bouclier.tscn")
const ACCEL := preload("res://scenes/structure_acceleration.tscn")
const NID := preload("res://scenes/structure_nid.tscn")
const BULLET := preload("res://scenes/bullet.tscn")
const EXPLOSION := preload("res://scripts/explosion.gd")

var _fails := 0
var _main: Node
var _player: Node3D
var _planet: Node3D
var _hz := 60.0


func _ready() -> void:
	_hz = float(Engine.physics_ticks_per_second)
	await _new_main(false)
	await _generateur()
	await _cumul()
	await _accelerateur()
	await _nid()
	await _chute()
	await _tirs()
	await _reperes()
	await _new_main(true)
	await _vague()
	print("TEST STRUCTURES : ", "OK" if _fails == 0 else "%d échec(s)" % _fails)
	get_tree().quit(1 if _fails else 0)


func _new_main(objectifs: bool) -> void:
	if _main:
		_main.queue_free()
		await _frames(3)
	_main = MAIN.instantiate()
	BANC.prepare(_main, false, objectifs)
	add_child(_main)
	await _frames(10)
	_player = _main.get_node("Player")
	_planet = get_tree().get_first_node_in_group("planets")
	_player.get_node("Health").invulnerable = true


# --- Générateur de bouclier --------------------------------------------------

func _generateur() -> void:
	var g := _place(BOUCLIER, 40.0, 0.0)
	var inside := _spawn(TIREUR, 36.0, 1.0, false)
	var outside := _spawn(TIREUR, 40.0, 20.0, false)
	await _frames(5)
	_check(g.active and inside.has_buff("bouclier") and is_equal_approx(inside.shield_left(), 4.0),
		"un ennemi dans le rayon reçoit le bouclier du Générateur (%.1f)" % inside.shield_left())
	_check(not outside.has_buff("bouclier") and outside.shield_left() == 0.0, "un ennemi à 20 m n'a rien")
	_check(g.beam_count() == 1, "un rayon relie le Générateur à l'ennemi buffé (%d)" % g.beam_count())
	inside._update_buff_visuals(0.016)
	var bubble := inside.get_node_or_null("BulleBouclier") as MeshInstance3D
	_check(bubble != null and bubble.visible, "une bulle entoure l'ennemi protégé")
	var hb: Hurtbox = inside.get_node("Hurtbox")
	var h: Health = inside.get_node("Health")
	hb.hit(3.0, _player)
	_check(h.hp == 4.0 and is_equal_approx(h.shield, 1.0), "le bouclier absorbe d'abord : 3 dégâts → PV 4, bouclier 1")
	hb.hit(3.0, _player)
	_check(h.hp == 2.0 and h.shield == 0.0, "puis les PV : 3 dégâts → PV 2, bouclier 0")
	# Une seule fois : il sort, revient, le bouclier ne revient pas.
	_move(inside, 70.0, 0.0)
	await _frames(4)
	_check(not inside.has_buff("bouclier"), "hors du rayon, plus de buff")
	_move(inside, 36.0, 1.0)
	await _frames(4)
	_check(inside.has_buff("bouclier") and inside.shield_left() == 0.0, "de retour dans le rayon : le bouclier ne se recharge pas (une fois par ennemi)")
	# Ce qui reste d'un bouclier est gardé hors du rayon.
	var other := _spawn(TIREUR, 38.0, -2.0, false)
	await _frames(4)
	other.get_node("Hurtbox").hit(1.5, _player)
	_move(other, 70.0, 5.0)
	await _frames(4)
	var away := other.shield_left()
	_move(other, 38.0, -2.0)
	await _frames(4)
	_check(away == 0.0 and is_equal_approx(other.shield_left(), 2.5),
		"un bouclier entamé (2,5) est inactif hors du rayon puis revient tel quel (%.1f)" % other.shield_left())
	# Destruction.
	var boom_before := _explosions()
	g.get_node("Hurtbox").hit(40.0, _player)
	await _frames(2)
	_check(not is_instance_valid(g), "40 dégâts détruisent le Générateur")
	_check(_explosions() > boom_before, "sa destruction fait une explosion")
	_check(not other.has_buff("bouclier") and other.shield_left() == 0.0, "les ennemis perdent leur bouclier")
	await _frames(int(_hz * 1.6))
	_check(_explosions() == boom_before, "l'explosion disparaît d'elle-même")
	for e in [inside, outside, other]:
		e.queue_free()
	await _frames(2)


func _cumul() -> void:
	var g1 := _place(BOUCLIER, 40.0, -4.0)
	var g2 := _place(BOUCLIER, 40.0, 4.0)
	var e := _spawn(TIREUR, 38.0, 0.0, false)
	await _frames(5)
	_check(is_equal_approx(e.shield_left(), 4.0), "pas de cumul : dans le rayon de 2 Générateurs, bouclier 4 (pas 8) (%.1f)" % e.shield_left())
	g1.get_node("Hurtbox").hit(100.0, _player)
	await _frames(2)
	_check(e.has_buff("bouclier") and is_equal_approx(e.shield_left(), 4.0), "un des deux détruit : l'autre le protège encore")
	g2.get_node("Hurtbox").hit(100.0, _player)
	await _frames(2)
	_check(not e.has_buff("bouclier"), "les deux détruits : plus de bouclier")
	e.queue_free()
	await _frames(int(_hz * 1.6))


# --- Accélérateur ------------------------------------------------------------

func _accelerateur() -> void:
	# Marche : un Mêlée dans le rayon contre un témoin hors du rayon.
	var a := _place(ACCEL, 34.0, 0.0)
	# 10 m derrière la structure, 3 m à côté : il la longe en marchant vers le robot
	# et reste ~1,7 s dans le rayon ; on mesure une fois lancé (mise en vitesse 0,65 s).
	var fast := _spawn(MELEE, 44.0, 3.0)
	var slow := _spawn(MELEE, 44.0, 30.0)
	await _frames(int(_hz * 0.8))
	var p1: Vector3 = fast.global_position
	var q1: Vector3 = slow.global_position
	await _frames(int(_hz * 0.4))
	var vf: float = fast.global_position.distance_to(p1) / 0.4
	var vs: float = slow.global_position.distance_to(q1) / 0.4
	_check(fast.has_buff("vitesse") and absf(vf / maxf(vs, 0.01) - 1.3) < 0.08,
		"Accélérateur : le Mêlée marche 30 %% plus vite (%.1f contre %.1f m/s)" % [vf, vs])
	fast._update_buff_visuals(0.016)
	var ring := fast.get_node_or_null("AnneauVitesse") as MeshInstance3D
	_check(ring != null and ring.visible, "un anneau orange marque l'ennemi accéléré")
	fast.queue_free()
	slow.queue_free()
	a.get_node("Hurtbox").hit(100.0, _player)
	await _frames(int(_hz * 1.6))
	# Cadence : un Tireur dans le rayon contre un témoin.
	var a2 := _place(ACCEL, 16.0, -8.0)
	var t_fast := _spawn(TIREUR, 16.0, -4.0)
	var t_slow := _spawn(TIREUR, 16.0, 12.0)
	var shots := {t_fast: [], t_slow: []}
	var seen := {}
	for i in int(_hz * 7.0):
		await get_tree().physics_frame
		for b in get_tree().get_nodes_in_group("enemy_projectiles"):
			if seen.has(b):
				continue
			seen[b] = true
			if shots.has(b.shooter):
				shots[b.shooter].append(i / _hz)
	var gap_f := _gap(shots[t_fast])
	var gap_s := _gap(shots[t_slow])
	_check(gap_f > 0.0 and gap_s > 0.0 and absf(gap_s / gap_f - 1.3) < 0.12,
		"le Tireur accéléré tire 30 %% plus souvent (%.2f s contre %.2f s entre deux tirs)" % [gap_f, gap_s])
	for n in [t_fast, t_slow]:
		n.queue_free()
	a2.get_node("Hurtbox").hit(100.0, _player)
	for b in get_tree().get_nodes_in_group("enemy_projectiles"):
		b.queue_free()
	await _frames(int(_hz * 1.6))


func _gap(times: Array) -> float:
	return times[1] - times[0] if times.size() >= 2 else -1.0


# --- Nid -----------------------------------------------------------------------

func _nid() -> void:
	var n := _place(NID, 30.0, 0.0)
	n.spawn_interval = 0.5
	await _frames(int(_hz * 1.7))
	var larvae := _larvae()
	_check(n.spawned == 1 and larvae.size() == 1, "le Nid pond une première larve après 1,5 s (%d)" % larvae.size())
	_check(larvae.size() == 1 and larvae[0].data.display_name == "Larve"
			and larvae[0].get_node("Health").max_hp == 1.0, "la larve est un petit ennemi à 1 PV")
	await _frames(int(_hz * 3.0))
	_check(n.alive_count() == 4 and _larvae().size() == 4, "au plus 4 larves vivantes à la fois (%d)" % _larvae().size())
	_larvae()[0].get_node("Hurtbox").hit(5.0, _player)
	await _frames(int(_hz * 0.8))
	_check(_larvae().size() == 4 and n.spawned == 5, "une larve tuée est remplacée (%d pondues)" % n.spawned)
	n.get_node("Hurtbox").hit(100.0, _player)
	await _frames(int(_hz * 1.5))
	_check(not is_instance_valid(n) and _larvae().size() == 4, "Nid détruit : plus de ponte, les larves restent")
	for l in _larvae():
		l.queue_free()
	await _frames(int(_hz * 1.0))


func _larvae() -> Array:
	return get_tree().get_nodes_in_group("enemies").filter(
		func(e): return e is EnemyBase and e.data and e.data.display_name == "Larve" and not e.is_queued_for_deletion())


# --- Chute ---------------------------------------------------------------------

func _chute() -> void:
	var e := _spawn(TIREUR, 30.0, 1.0, false)
	var g := _place(BOUCLIER, 30.0, 0.0, true)
	var rest: Vector3 = g._rest.origin
	await _frames(3)
	var h: Health = g.get_node("Health")
	g.get_node("Hurtbox").hit(10.0, _player)
	_check(g.global_position.distance_to(rest) > 25.0 and h.hp == h.max_hp and not g.active,
		"la structure tombe du ciel (%.0f m au-dessus), invulnérable pendant la chute" % g.global_position.distance_to(rest))
	_check(not e.has_buff("bouclier"), "pas de buff pendant la chute")
	await _frames(int(_hz * (g.drop_time + 0.1)))
	_check(g.active and g.global_position.distance_to(rest) < 0.05, "elle se pose à sa place après %.1f s" % g.drop_time)
	await _frames(3)
	_check(e.has_buff("bouclier"), "une fois posée, elle donne son buff")
	g.get_node("Hurtbox").hit(10.0, _player)
	_check(h.hp == h.max_hp - 10.0, "posée, elle prend des dégâts")
	g.get_node("Hurtbox").hit(100.0, _player)
	e.queue_free()
	await _frames(int(_hz * 1.6))


# --- Tirs, collisions et visée du joueur ----------------------------------------

func _tirs() -> void:
	var g := _place(ACCEL, 9.0, 0.0)
	await _frames(3)
	var h: Health = g.get_node("Health")
	# Une vraie balle du joueur, tirée à hauteur du corps vers la structure.
	var b := BULLET.instantiate()
	b.planet = _planet
	b.shooter = _player
	var up: Vector3 = _player.get_up()
	var to: Vector3 = g.global_position - _player.global_position
	to = (to - up * to.dot(up)).normalized()
	b.direction = to
	_main.add_child(b)
	b.global_position = _player.global_position + up * 1.5 + to * 1.5
	await _frames(int(_hz * 0.6))
	_check(h.hp == h.max_hp - 1.0, "une balle du joueur touche la structure (PV %.0f / %.0f)" % [h.hp, h.max_hp])
	await _frames(2)
	_check(_player._aim_on_target, "le viseur passe au rouge sur la structure")
	# Le robot se cogne à la structure.
	Input.action_press("forward")
	await _frames(int(_hz * 1.5))
	Input.action_release("forward")
	var d := _flat(_player.global_position, g.global_position)
	_check(d > g.get_radius() - 0.2, "le robot se cogne à la structure au lieu de la traverser (%.1f m du centre)" % d)
	g.get_node("Hurtbox").hit(100.0, _player)
	await _frames(int(_hz * 1.6))


# --- Repères des ennemis (HUD) -------------------------------------------------

func _reperes() -> void:
	# Sans écran, la fenêtre est minuscule et les repères ne se dessinent pas.
	var size_before := get_tree().root.size
	get_tree().root.size = Vector2i(1280, 720)
	var hud = _player.get_node("HUD/Reperes")
	print("  (fenêtre %s)" % [hud.get_viewport_rect().size])
	var ahead := _spawn(MELEE, 10.0, 0.0, false)
	await _frames(3)
	var m: Array = hud.markers()
	_check(m.is_empty(), "un ennemi visible devant le robot n'a pas de repère (%d)" % m.size())
	ahead.queue_free()
	var behind := _spawn(MELEE, -20.0, 0.0, false)
	var right := _spawn(TIREUR, 2.0, 30.0, false)
	var far := _spawn(MELEE, 70.0, 0.0, false)
	var nest := _place(NID, -30.0, -10.0)
	await _frames(3)
	m = hud.markers()
	var by := {}
	for k in m:
		for e in k.nodes:
			by[e] = k
	var c: Vector2 = hud.get_viewport_rect().size * 0.5
	_check(m.size() == 4, "4 repères : derrière, à droite, derrière la crête, le Nid (%d)" % m.size())
	_check(by.has(behind) and not by[behind].horizon and by[behind].pos.y > c.y * 1.6 and absf(by[behind].pos.x - c.x) < 40.0
		and by[behind].dir.y > 0.9, "l'ennemi juste derrière le robot : flèche en bas au milieu, pointée vers le bas")
	_check(by.has(right) and not by[right].horizon and by[right].pos.x > c.x * 1.6 and by[right].dir.x > 0.5,
		"l'ennemi à droite : flèche au bord droit, pointée vers la droite")
	_check(by.has(far) and by[far].horizon and by[far].dir == Vector2.DOWN and absf(by[far].pos.x - c.x) < 60.0
		and by[far].pos.y > c.y * 0.4 and by[far].pos.y < c.y * 1.6,
		"l'ennemi devant, caché derrière la crête : flèche vers le bas, posée sur l'horizon devant (%s)" % [by[far].pos if by.has(far) else "-"])
	_check(by.has(nest) and by[nest].structure and not by[nest].horizon and by[nest].pos.x < c.x and by[nest].pos.y > c.y,
		"le Nid (derrière, à gauche) : losange de structure en bas à gauche")
	var high := m.filter(func(k): return not k.horizon and k.pos.y < c.y - 1.0)
	_check(high.is_empty(), "aucune flèche de bord dans le haut de l'écran (%d)" % high.size())
	_check(by.has(behind) and absf(by[behind].distance - 20.0) < 1.5, "la distance affichée est la vraie (%.1f m, attendu 20)" % [by[behind].distance if by.has(behind) else -1.0])
	_check(by.has(behind) and by.has(far) and by[behind].near > by[far].near, "plus proche = repère plus grand et plus opaque")
	for e in [behind, right, far]:
		e.queue_free()
	nest.get_node("Hurtbox").hit(100.0, _player)
	await _frames(int(_hz * 1.6))
	await _groupes(hud)
	get_tree().root.size = size_before


## Repères groupés : un paquet d'ennemis = une flèche « ×N », qui ne change pas
## au moindre mouvement.
func _groupes(hud) -> void:
	var pack := [_spawn(MELEE, -40.0, -14.0, false), _spawn(MELEE, -42.0, -18.0, false),
		_spawn(MELEE, -38.0, -17.0, false), _spawn(TIREUR, -41.0, -12.0, false)]
	var line := [_spawn(SPRAY, 1.0, 25.0, false), _spawn(SPRAY, 1.0, 45.0, false)]
	var lone := _spawn(MELEE, -25.0, 30.0, false)
	await _frames(3)
	var m: Array = hud.markers()
	var by := _by_node(m)
	var g: Dictionary = by.get(pack[0], {})
	var nearest := INF
	for e in pack:
		nearest = minf(nearest, _player.global_position.distance_to(e.global_position))
	_check(m.size() == 4, "4 repères : un paquet de 4, 2 Spray à 20 m l'un de l'autre, un isolé (%d)" % m.size())
	_check(not g.is_empty() and g.count == 4 and pack.all(func(e): return by.get(e) == g),
		"4 ennemis à quelques mètres les uns des autres : une seule flèche « ×4 » (%s)" % [g.get("count", 0)])
	_check(not g.is_empty() and g.color == hud._color_of(pack[0]),
		"sa couleur est celle du type le plus nombreux (3 Mêlée, 1 Tireur)")
	_check(not g.is_empty() and absf(g.distance - nearest) < 0.1,
		"elle affiche la distance du plus proche (%.1f m, attendu %.1f)" % [g.get("distance", -1.0), nearest])
	_check(by.has(line[0]) and by.has(line[1]) and by[line[0]] != by[line[1]],
		"2 ennemis à 20 m l'un de l'autre, même dans la même direction : pas groupés")
	_check(by.has(lone) and by[lone].count == 1, "un ennemi isolé garde sa flèche")

	# Le paquet s'agite (chacun bouge de ±2 m à chaque frame pendant 1 s) :
	# toujours une seule flèche « ×4 », jamais de changement.
	var homes := [Vector2(-40, -14), Vector2(-42, -18), Vector2(-38, -17), Vector2(-41, -12)]
	var changes := 0
	var prev := m.size()
	for f in int(_hz):
		for i in pack.size():
			_move(pack[i], homes[i].x + randf_range(-2.0, 2.0), homes[i].y + randf_range(-2.0, 2.0))
		await _frames(1)
		m = hud.markers()
		by = _by_node(m)
		if m.size() != prev or by.get(pack[0], {}).get("count", 0) != 4:
			changes += 1
		prev = m.size()
	_check(changes == 0, "un paquet qui s'agite garde la même flèche « ×4 » (%d changements en 1 s)" % changes)
	for e in pack + line + [lone]:
		e.queue_free()
	await _frames(2)

	# Hystérésis : deux ennemis se groupent à 6 m, restent groupés jusqu'à 12 m.
	var a := _spawn(MELEE, -30.0, 0.0, false)
	var b := _spawn(MELEE, -30.0, 5.0, false)
	await _frames(3)
	var n5: int = hud.markers().size()
	_move(b, -30.0, 9.0)
	await _frames(3)
	var n9: int = hud.markers().size()
	_move(b, -30.0, 14.0)
	await _frames(3)
	var n14: int = hud.markers().size()
	_move(b, -30.0, 9.0)
	await _frames(3)
	var n9_back: int = hud.markers().size()
	_move(b, -30.0, 5.0)
	await _frames(3)
	var n5_back: int = hud.markers().size()
	_check(n5 == 1 and n9 == 1, "2 ennemis à 5 m : groupés, et toujours groupés à 9 m (%d puis %d flèches)" % [n5, n9])
	_check(n14 == 2 and n9_back == 2 and n5_back == 1,
		"séparés à 14 m, encore séparés en revenant à 9 m, regroupés à 5 m (%d, %d, %d flèches)" % [n14, n9_back, n5_back])
	b.queue_free()

	# Un ennemi qui passe un instant dans le champ (0,15 s) : son repère ne
	# clignote pas ; visible plus longtemps (0,6 s), le repère disparaît.
	await _frames(3)
	var blinks := 0
	_move(a, 12.0, 0.0)  # devant le robot : visible
	for f in int(_hz * 0.15):
		await _frames(1)
		if hud.markers().is_empty():
			blinks += 1
	_move(a, -30.0, 0.0)
	await _frames(3)
	_check(blinks == 0 and hud.markers().size() == 1,
		"vu 0,15 s seulement : le repère reste (%d frames sans repère)" % blinks)
	_move(a, 12.0, 0.0)
	await _frames(int(_hz * 0.6))
	_check(hud.markers().is_empty(), "vu 0,6 s : le repère disparaît")
	a.queue_free()
	await _frames(2)

	# Foule : 20 ennemis en 4 paquets de 5 = 4 flèches.
	var crowd := []
	for c in [Vector2(-45, 0), Vector2(0, -40), Vector2(0, 40), Vector2(-35, -35)]:
		for o in [Vector2.ZERO, Vector2(2, 1.5), Vector2(-2, 1), Vector2(1, -2), Vector2(-1.5, -2)]:
			crowd.append(_spawn(MELEE, c.x + o.x, c.y + o.y, false))
	await _frames(3)
	m = hud.markers()
	_check(m.size() == 4 and m.all(func(k): return k.count == 5),
		"20 ennemis en 4 paquets : 4 flèches « ×5 » au lieu de 20 (%d flèches)" % m.size())
	for e in crowd:
		e.queue_free()
	await _frames(2)


func _by_node(m: Array) -> Dictionary:
	var by := {}
	for k in m:
		for e in k.nodes:
			by[e] = k
	return by


# --- Vague : place près de la base, la vague attend la structure ----------------

func _vague() -> void:
	var wm: WaveManager = _main.get_node("WaveManager")
	var w := WaveData.new()
	var gr := WaveGroup.new()
	gr.enemy = NID
	gr.count = 1
	gr.near_objectives = true
	w.groups = [gr]
	wm.waves = [w]
	var cleared := [false]
	wm.wave_cleared.connect(func(_i, _t): cleared[0] = true)
	wm.start(0.0)
	await _frames(3)
	var n := get_tree().get_first_node_in_group("enemy_structures") as EnemyStructure
	_check(n != null, "un groupe « près de la base » fait apparaître la structure")
	if n == null:
		return
	var rest: Vector3 = n._rest.origin
	var best := INF   # objectif le plus proche (centre)
	var edge := INF   # bord d'objectif le plus proche
	for o in get_tree().get_nodes_in_group("objectives"):
		best = minf(best, o.global_position.distance_to(rest))
		edge = minf(edge, o.global_position.distance_to(rest) - o.get_radius())
	_check(best >= 14.9 and best <= 25.1 and edge >= 7.9,
		"elle tombe entre 15 et 25 m de la base, à 15 m au moins de chaque objectif (%.1f m du centre le plus proche, %.1f m du bord)" % [best, edge])
	n.spawn_interval = 0.5
	await _frames(int(_hz * (n.drop_time + n.first_delay + 0.2)))
	_check(wm.enemies_left() == 2, "le Nid et sa larve comptent dans la vague (%d restants)" % wm.enemies_left())
	n.get_node("Hurtbox").hit(100.0, _player)
	await _frames(3)
	for l in _larvae():
		l.queue_free()
	await _frames(3)
	_check(cleared[0], "la vague se termine quand le Nid et ses larves sont détruits")


# --- Outils -----------------------------------------------------------------------

## Place une structure au sol, `dist` m devant le robot et `side` m à droite.
func _place(scene: PackedScene, dist: float, side: float, drop := false) -> EnemyStructure:
	var s := scene.instantiate() as EnemyStructure
	s.drop = drop
	s.transform = _ground_transform(dist, side)
	_main.add_child(s)
	return s


func _ground_transform(dist: float, side: float) -> Transform3D:
	var center := _planet.global_position
	var up: Vector3 = _player.get_up()
	var fwd: Vector3 = -_player.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var right := fwd.cross(up)
	var p := _player.global_position + fwd * dist + right * side
	var dir := (p - center).normalized()
	var r := (p - center).length()
	var q := PhysicsRayQueryParameters3D.create(center + dir * (r + 30.0), center + dir * (r - 30.0), CollisionLayers.MONDE)
	var hit := get_viewport().world_3d.direct_space_state.intersect_ray(q)
	var pos: Vector3 = hit.position if not hit.is_empty() else p
	var f := (fwd - dir * fwd.dot(dir)).normalized()
	return Transform3D(Basis(f.cross(dir), dir, -f).orthonormalized(), pos)


func _spawn(scene: PackedScene, dist: float, side: float, moving := true) -> EnemyBase:
	var e := scene.instantiate() as EnemyBase
	e.data = e.data.duplicate()
	e.data.speed_variation = 0.0
	var t := _ground_transform(dist, side)
	e.transform = Transform3D(t.basis.rotated(t.basis.y, PI), t.origin + t.basis.y * 0.8)
	_main.add_child(e)
	if not moving:
		e.set_physics_process(false)
	return e


## Téléporte un ennemi immobile à `dist` m devant le robot, `side` m à droite.
func _move(e: Node3D, dist: float, side: float) -> void:
	var t := _ground_transform(dist, side)
	e.global_position = t.origin + t.basis.y * 0.8


func _flat(a: Vector3, b: Vector3) -> float:
	var up := (a - _planet.global_position).normalized()
	var v := b - a
	return (v - up * v.dot(up)).length()


func _explosions() -> int:
	return _main.get_children().filter(func(n): return n.get_script() == EXPLOSION).size()


func _check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  ÉCHEC ") + what)
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
