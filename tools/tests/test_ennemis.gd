extends Node
## Test des ennemis à distance (Tireur, Spray, AOE) et de l'écartement des Mêlée.
##   Godot_console.exe --headless --path . res://tools/tests/test_ennemis.tscn
## Code de sortie 0 = tout est bon.

const MAIN := preload("res://scenes/main.tscn")
const BANC := preload("res://tools/tests/banc.gd")
const TIREUR := preload("res://scenes/enemy_tireur.tscn")
const SPRAY := preload("res://scenes/enemy_spray.tscn")
const AOE := preload("res://scenes/enemy_aoe.tscn")
const MELEE := preload("res://scenes/enemy_melee.tscn")

var _fails := 0
var _main: Node
var _player: Node3D
var _php: Health
var _hz := 60.0
var _shots: Array[Node] = []


func _ready() -> void:
	_hz = float(Engine.physics_ticks_per_second)
	get_tree().node_added.connect(func(n):
		if n.get_script() == preload("res://scripts/bullet.gd") and n.collision_layer == CollisionLayers.PROJECTILES_ENNEMIS:
			_shots.append(n))
	await _new_main(false)
	await _tireur()
	await _spray()
	await _melee_file()
	await _new_main(true)
	await _objectifs()
	print("TEST ENNEMIS : ", "OK" if _fails == 0 else "%d échec(s)" % _fails)
	get_tree().quit(1 if _fails else 0)


# --- Tireur ---------------------------------------------------------------

func _tireur() -> void:
	var t := _spawn(TIREUR, 32.0) as EnemyRanged
	var hp0 := _php.hp
	var glow := false
	var shot_t := -1.0
	var hit_t := -1.0
	var d_shot := 0.0
	var bullet: Node = null
	for i in int(_hz * 8):
		await get_tree().physics_frame
		if t.state == t.State.ANNONCE and t._materials[0].emission_enabled:
			glow = true
		if shot_t < 0.0 and not _shots.is_empty():
			shot_t = i / _hz
			bullet = _shots[0]
			d_shot = t.distance_to_target()
		if _php.hp < hp0:
			hit_t = i / _hz
			break
	_check(glow, "Tireur : l'annonce se voit (le corps s'allume)")
	_check(shot_t > 0.0 and d_shot >= t.min_range - 0.5 and d_shot <= t.data.attack_range + 0.5,
		"Tireur : il s'arrête à distance et tire de %.1f m (entre %d et %d m)" % [d_shot, int(t.min_range), int(t.data.attack_range)])
	_check(is_equal_approx(hp0 - _php.hp, t.data.damage),
		"Tireur : le projectile touche le joueur immobile : -%d PV (PV %d)" % [int(t.data.damage), int(_php.hp)])
	var flight := hit_t - shot_t
	_check(flight > 0.6, "Tireur : projectile lent et visible (%.1f s de vol sur %.0f m)" % [flight, d_shot])

	# Esquive : un pas de côté de 3 m dès qu'il tire.
	_php.hp = _php.max_hp
	_shots.clear()
	var dodged := false
	for i in int(_hz * 6):
		await get_tree().physics_frame
		if not dodged and not _shots.is_empty():
			dodged = true
			_side_step(3.0)
		if dodged and _shots.all(func(s): return not is_instance_valid(s)):
			break
	_check(dodged and _php.hp == _php.max_hp, "Tireur : un pas de côté de 3 m quand il tire esquive le projectile (PV %d)" % int(_php.hp))

	# Trop près : il recule jusqu'à sa distance de tir.
	t.global_transform = _ahead_transform(5.0, 0.0)
	t._set_state(t.State.APPROCHE)
	t._cooldown_left = 3.0
	await _frames(int(_hz * 2.5))
	_check(t.distance_to_target() >= 9.0, "Tireur : le joueur à 5 m, il recule (%.1f m après 2,5 s)" % t.distance_to_target())
	var hb: Health = t.get_node("Health")
	_check(hb.max_hp == 4.0, "Tireur : 4 PV")
	t.queue_free()
	await _frames(2)

	# Pas de tir dans un mur : il avance et contourne jusqu'à avoir une ligne de tir.
	_php.hp = _php.max_hp
	var wall := _wall(16.0, Vector3(8, 5, 1.5))
	var t2 := _spawn(TIREUR, 30.0) as EnemyRanged
	_shots.clear()
	var blocked_shot := false
	var hit := false
	var prev: int = t2.state
	for i in int(_hz * 12):
		await get_tree().physics_frame
		var fired: bool = t2.state == t2.State.ATTAQUE and prev != t2.State.ATTAQUE
		prev = t2.state
		if fired and not t2.has_line_of_fire(t2._aim, t2.muzzle_height):
			blocked_shot = true
		if _php.hp < _php.max_hp:
			hit = true
			break
	_check(not blocked_shot and hit, "Tireur : un mur entre lui et le joueur : il ne tire pas dedans, il contourne et touche")
	t2.queue_free()
	wall.queue_free()
	await _frames(2)


# --- Spray ----------------------------------------------------------------

func _spray() -> void:
	_php.hp = _php.max_hp
	_shots.clear()
	var s := _spawn(SPRAY, 22.0) as EnemyRanged
	var d_fire := -1.0
	for i in int(_hz * 8):
		await get_tree().physics_frame
		if d_fire < 0.0 and not _shots.is_empty():
			d_fire = s.distance_to_target()
		if s.state == s.State.RECUPERE:
			break
	await _frames(int(_hz * 1.2))
	var n := _shots.size()
	_check(d_fire > 0.0 and d_fire <= s.data.attack_range + 0.5, "Spray : il s'approche à %.1f m (portée %d m)" % [d_fire, int(s.data.attack_range)])
	_check(n == s.salvos * s.pellets, "Spray : gerbe de %d projectiles (%d salves de %d)" % [n, s.salvos, s.pellets])
	var lost := _php.max_hp - _php.hp
	_check(lost > 0.0 and lost <= n * s.data.damage, "Spray : le joueur en face est touché : -%d PV" % int(lost))

	# De côté : on passe sur son flanc pendant que sa visée est figée.
	_php.hp = _php.max_hp
	s._cooldown_left = 0.0
	var moved := false
	for i in int(_hz * 8):
		await get_tree().physics_frame
		if not moved and s.state == s.State.ANNONCE and s._state_time > s.telegraph_time * s.telegraph_track_ratio:
			moved = true
			_move_beside(s, 5.0)
		if moved and s.state == s.State.RECUPERE:
			break
	var a0 := absf(s.angle_to_point(_player.global_position))
	await _frames(int(_hz * 1.2))
	_check(moved and _php.hp == _php.max_hp, "Spray : sur son flanc pendant l'annonce, la gerbe rate (PV %d)" % int(_php.hp))
	# Il tourne lentement : à la fin de la gerbe, le joueur est encore sur son flanc.
	_check(s.data.turn_speed <= 1.6 and a0 > deg_to_rad(60.0),
		"Spray : il tourne lentement (%.1f rad/s) : à la fin de la gerbe, le joueur est encore à %.0f° sur son flanc" % [s.data.turn_speed, rad_to_deg(a0)])
	s.queue_free()
	await _frames(2)


# --- Mêlée : écartement (T52) ---------------------------------------------

func _melee_file() -> void:
	# Deux Mêlée prêts à frapper, l'un 2,5 m derrière l'autre, droit sur le joueur.
	for sep in [0.0, 1.0]:
		_php.hp = _php.max_hp
		var a := _spawn(MELEE, 20.0)
		var b := _spawn(MELEE, 22.5)
		a.separation_strength = sep
		b.separation_strength = sep
		var bumped := false
		var lateral := 0.0
		var both := false
		for i in int(_hz * 4):
			await get_tree().physics_frame
			if not is_instance_valid(a) or not is_instance_valid(b):
				break
			if a.state == a.State.APPROCHE and b.state == b.State.APPROCHE:
				for k in b.get_slide_collision_count():
					if b.get_slide_collision(k).get_collider() == a:
						bumped = true
			lateral = maxf(lateral, _lateral(a, b))
			if a.state >= a.State.ANNONCE and b.state >= b.State.ANNONCE:
				both = true
				break
		if sep == 0.0:
			_check(lateral < 1.0, "(témoin) sans écartement, les deux Mêlée restent en file (écart latéral %.1f m)" % lateral)
		else:
			_check(lateral >= 1.5 and not bumped and both,
				"Mêlée prêts : ils s'écartent au lieu de faire la queue (écart latéral %.1f m, les deux attaquent)" % lateral)
		if is_instance_valid(a):
			a.queue_free()
		if is_instance_valid(b):
			b.queue_free()
		await _frames(5)


# --- Objectifs : Tireur et AOE --------------------------------------------

func _objectifs() -> void:
	var dome: Objective = _main.get_node("Objectifs/Dome")
	# Le joueur loin de la base : ils visent les objectifs.
	var t := _spawn_near(TIREUR, dome, 28.0) as EnemyRanged
	var hp0 := dome.health.hp
	for i in int(_hz * 10):
		await get_tree().physics_frame
		if dome.health.hp < hp0:
			break
	_check(dome.health.hp < hp0, "Tireur : il tire sur un objectif (Dôme %d → %d PV)" % [int(hp0), int(dome.health.hp)])
	t.queue_free()

	var a := _spawn_near(AOE, dome, 30.0) as EnemyRanged
	_check((a.get_node("Health") as Health).max_hp == 15.0, "AOE : 15 PV (résistant)")
	hp0 = dome.health.hp
	var zone: Node3D = null
	var zone_t := -1.0
	var boom_t := -1.0
	var d_cast := 0.0
	for i in int(_hz * 16):
		await get_tree().physics_frame
		if zone == null:
			for n in _main.get_children():
				if n.get_script() == preload("res://scripts/aoe_zone.gd"):
					zone = n
					zone_t = i / _hz
					d_cast = a.distance_to_target()
		if zone_t > 0.0 and dome.health.hp < hp0:
			boom_t = i / _hz
			break
	_check(zone != null and a.target == dome, "AOE : il marque une zone sur l'objectif (lancée à %.1f m du bord)" % d_cast)
	_check(boom_t > 0.0 and absf(boom_t - zone_t - a.zone_delay) < 0.1,
		"AOE : la zone explose %.1f s après le marquage" % (boom_t - zone_t))
	_check(is_equal_approx(hp0 - dome.health.hp, a.data.damage), "AOE : l'objectif perd %d PV" % int(hp0 - dome.health.hp))
	a.queue_free()
	await _frames(int(_hz * 0.5))

	# Le joueur dans la zone : touché ; sorti à temps : rien.
	for leave in [false, true]:
		_php.hp = _php.max_hp
		var a2 := _spawn(AOE, 14.0) as EnemyRanged
		a2.data = a2.data.duplicate()
		a2.data.aggro_range = 30.0  # vise le joueur
		var placed := false
		for i in int(_hz * 8):
			await get_tree().physics_frame
			if not placed:
				for n in _main.get_children():
					if n.get_script() == preload("res://scripts/aoe_zone.gd"):
						placed = true
						if leave:
							_side_step(a2.zone_radius + 2.0)
			elif _php.hp < _php.max_hp or i / _hz > 6.0:
				break
		await _frames(int(_hz * (a2.zone_delay + 0.2)))
		if leave:
			_check(placed and _php.hp == _php.max_hp, "AOE : le joueur sort de la zone avant l'explosion : pas touché")
		else:
			_check(placed and is_equal_approx(_php.max_hp - _php.hp, a2.data.damage),
				"AOE : le joueur resté dans la zone prend %d PV" % int(_php.max_hp - _php.hp))
		a2.queue_free()
		await _frames(int(_hz * 0.5))


# --- Outils ---------------------------------------------------------------

func _new_main(objectifs: bool) -> void:
	if _main:
		_main.queue_free()
		await _frames(2)
	_main = MAIN.instantiate()
	BANC.prepare(_main, false, objectifs)
	add_child(_main)
	await _frames(10)
	_player = _main.get_node("Player")
	_php = _player.get_node("Health")
	_php.invulnerable = false


## Transform posé à `dist` m devant le joueur, décalé de `side` m sur sa droite,
## tourné vers le joueur.
func _ahead_transform(dist: float, side: float) -> Transform3D:
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	var up: Vector3 = _player.get_up()
	var fwd: Vector3 = -_player.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var right := fwd.cross(up)
	var r := _player.global_position.distance_to(planet.global_position) + 1.0
	var p := _player.global_position + fwd * dist + right * side
	var dir := (p - planet.global_position).normalized()
	var pos := planet.global_position + dir * r
	var look := _player.global_position - pos
	look -= dir * look.dot(dir)
	return Transform3D(Basis.looking_at(look.normalized(), dir), pos)


func _spawn(scene: PackedScene, dist: float, side := 0.0) -> EnemyBase:
	var e := scene.instantiate() as EnemyBase
	e.data = e.data.duplicate()
	e.data.speed_variation = 0.0
	e.transform = _ahead_transform(dist, side)
	_main.add_child(e)
	return e


## Un ennemi à `dist` m du centre de l'objectif, du côté opposé au joueur.
func _spawn_near(scene: PackedScene, o: Objective, dist: float) -> EnemyBase:
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	var c := planet.global_position
	var up := (o.global_position - c).normalized()
	var away := o.global_position - _player.global_position
	away = (away - up * away.dot(up)).normalized()
	var p := o.global_position + away * dist
	var dir := (p - c).normalized()
	var pos := c + dir * (o.global_position.distance_to(c) + 3.0)
	var look := o.global_position - pos
	look -= dir * look.dot(dir)
	var e := scene.instantiate() as EnemyBase
	e.data = e.data.duplicate()
	e.data.speed_variation = 0.0
	e.transform = Transform3D(Basis.looking_at(look.normalized(), dir), pos)
	_main.add_child(e)
	return e


func _side_step(dist: float) -> void:
	var up: Vector3 = _player.get_up()
	var right: Vector3 = (-_player.global_basis.z).cross(up).normalized()
	_player.global_position += right * dist


## Place le joueur sur le flanc droit de `e`, à `dist` m.
func _move_beside(e: Node3D, dist: float) -> void:
	var up: Vector3 = _player.get_up()
	var fwd: Vector3 = -e.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var right := fwd.cross(up)
	var p := e.global_position + right * dist
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	var r := _player.global_position.distance_to(planet.global_position)
	_player.global_position = planet.global_position + (p - planet.global_position).normalized() * r
	_player.velocity = Vector3.ZERO


## Écart latéral (m) entre deux ennemis, perpendiculairement à la ligne qui va au joueur.
func _lateral(a: Node3D, b: Node3D) -> float:
	var up: Vector3 = _player.get_up()
	var to: Vector3 = a.global_position - _player.global_position
	to = (to - up * to.dot(up)).normalized()
	var right := to.cross(up)
	return absf((b.global_position - a.global_position).dot(right))


## Mur (couche monde) à `dist` m devant le joueur, en travers.
func _wall(dist: float, size: Vector3) -> StaticBody3D:
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	var up: Vector3 = _player.get_up()
	var fwd: Vector3 = -_player.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var axis := up.cross(fwd).normalized()
	var r := _player.global_position.distance_to(planet.global_position)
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
	_main.add_child(body)
	return body


func _check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  ÉCHEC ") + what)
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
