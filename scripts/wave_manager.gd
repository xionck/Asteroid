class_name WaveManager
extends Node
## Enchaîne les vagues (docs/conception.md §2) : fait apparaître les ennemis
## de chaque WaveData aux points d'apparition (Marker3D du groupe
## `spawn_points`), attend qu'ils soient tous morts, laisse un répit, puis
## lance la vague suivante. Les ennemis sont ajoutés au parent de ce nœud.

signal wave_started(index: int, total: int)       ## index commence à 0
signal wave_cleared(index: int, total: int)
signal all_waves_cleared()
signal enemies_left_changed(count: int)

@export var waves: Array[WaveData] = []
@export var autostart := true            ## lance la première vague tout seul
@export var first_delay := 3.0           ## attente avant la première vague (s)
@export var break_time := 5.0            ## répit entre deux vagues (s)
## Distance minimale au joueur d'un point d'apparition choisi au hasard (m).
@export var min_spawn_distance := 40.0
## Distance minimale à un objectif (m) : on n'apparaît pas au pied de la base.
@export var min_objective_distance := 25.0
## Le point est tiré au hasard parmi les N plus proches du joueur au-delà de
## min_spawn_distance : les ennemis arrivent vite, mais pas toujours du même côté.
@export var spawn_choice_count := 3
## Les ennemis d'un groupe sortent en éventail autour du point (rayon, m).
@export var spawn_scatter := 3.0
## Structures ennemies (groupes `near_objectives`) : distance au centre d'un objectif
## intact, entre ces deux valeurs (m).
@export var structure_min_distance := 15.0
@export var structure_max_distance := 25.0
## Écart minimal (m) entre une structure et un objectif, une autre structure ou le joueur.
@export var structure_clearance := 8.0

var current := -1          # vague en cours (-1 = pas encore commencé)
var alive := 0             # ennemis de la vague encore en vie
var to_spawn := 0          # ennemis de la vague pas encore apparus
var break_left := 0.0      # répit restant avant la prochaine vague (s)
var finished := false

var _pending: Array = []   # [temps, groupe, point] des apparitions à venir
var _wave_time := 0.0
var _waiting := false


func _ready() -> void:
	if autostart:
		start(first_delay)


## Lance les vagues depuis le début, après `delay` s.
func start(delay := 0.0) -> void:
	current = -1
	finished = false
	_begin_break(delay)


func _begin_break(time: float) -> void:
	_waiting = true
	break_left = time


func _physics_process(delta: float) -> void:
	if finished or (current < 0 and not _waiting):
		return
	if _waiting:
		break_left -= delta
		if break_left <= 0.0:
			_waiting = false
			_start_wave(current + 1)
		return
	_wave_time += delta
	while not _pending.is_empty() and _pending[0][0] <= _wave_time:
		var p: Array = _pending.pop_front()
		_spawn(p[1], p[2])


func _start_wave(index: int) -> void:
	current = index
	_wave_time = 0.0
	_pending.clear()
	var wave := waves[index]
	for g in wave.groups:
		if g == null or g.enemy == null:
			continue
		var point := _pick_point(g.spawn_point)
		for i in g.count:
			_pending.append([g.delay + i * g.interval, g, point])
	_pending.sort_custom(func(a, b): return a[0] < b[0])
	to_spawn = _pending.size()
	alive = 0
	wave_started.emit(index, waves.size())
	enemies_left_changed.emit(enemies_left())
	if to_spawn == 0:
		_on_wave_done()


## Ennemis restants de la vague (en vie + à venir).
func enemies_left() -> int:
	return alive + to_spawn


func _spawn(group: WaveGroup, point: Node3D) -> void:
	to_spawn -= 1
	var enemy := group.enemy.instantiate() as Node3D
	var planet := get_tree().get_first_node_in_group("planets") as Node3D
	if group.near_objectives and planet:
		var place := near_objectives_place(planet)
		if place != Transform3D.IDENTITY:
			enemy.transform = place
			track(enemy)
			get_parent().add_child(enemy)
			enemies_left_changed.emit(enemies_left())
			return
	var pos := point.global_position if point else Vector3.UP * 84.0
	if planet:
		var up := (pos - planet.global_position).normalized()
		var side := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD).normalized()
		var offset := side.rotated(up, randf() * TAU) * randf() * spawn_scatter
		pos += offset
		# Tourné vers le joueur s'il y en a un (sinon au hasard).
		var player := get_tree().get_first_node_in_group("players") as Node3D
		var look := player.global_position - pos if player else side
		look -= up * look.dot(up)
		if look.length_squared() < 0.01:
			look = side
		enemy.transform = Transform3D(Basis.looking_at(look.normalized(), up), pos)
	else:
		enemy.position = pos
	track(enemy)
	get_parent().add_child(enemy)
	enemies_left_changed.emit(enemies_left())


## Compte `node` dans la vague en cours : elle ne finit pas tant qu'il existe
## (ennemis, structures, larves d'un Nid). Sans vague en cours, ne fait rien.
func track(node: Node) -> void:
	if current < 0 or finished:
		return
	alive += 1
	node.tree_exited.connect(_on_enemy_gone)
	enemies_left_changed.emit(enemies_left())


func _on_enemy_gone() -> void:
	alive -= 1
	enemies_left_changed.emit(enemies_left())
	if alive <= 0 and to_spawn <= 0 and not _waiting and not finished:
		_on_wave_done()


func _on_wave_done() -> void:
	wave_cleared.emit(current, waves.size())
	if current + 1 >= waves.size():
		finished = true
		all_waves_cleared.emit()
	else:
		_begin_break(break_time)


## Point d'apparition : celui d'indice `index`, ou au hasard parmi les
## spawn_choice_count plus proches du joueur à plus de min_spawn_distance
## (le plus loin si aucun ne l'est).
func _pick_point(index: int) -> Node3D:
	var points := get_tree().get_nodes_in_group("spawn_points")
	if points.is_empty():
		return null
	if index >= 0 and index < points.size():
		return points[index]
	var player := get_tree().get_first_node_in_group("players") as Node3D
	if player == null:
		return points[randi() % points.size()]
	var pp := player.global_position
	var ok := points.filter(func(p): return _far_from_objectives(p.global_position))
	if not ok.is_empty():
		points.assign(ok)
	var far := points.filter(func(p): return p.global_position.distance_to(pp) >= min_spawn_distance)
	if far.is_empty():
		far = points.duplicate()
		far.sort_custom(func(a, b): return a.global_position.distance_to(pp) > b.global_position.distance_to(pp))
		return far[0]
	far.sort_custom(func(a, b): return a.global_position.distance_to(pp) < b.global_position.distance_to(pp))
	return far[randi() % mini(maxi(spawn_choice_count, 1), far.size())]


func _far_from_objectives(pos: Vector3) -> bool:
	for o in get_tree().get_nodes_in_group("objectives"):
		if (o as Node3D).global_position.distance_to(pos) < min_objective_distance:
			return false
	return true


## Place au sol (Transform3D, axe Y = le haut) près d'un objectif intact pris au
## hasard : entre structure_min_distance et structure_max_distance m de son
## centre, sur le sol de la lune (pas sur un rocher), à structure_min_distance m au
## moins du centre de CHAQUE objectif et structure_clearance m de leur bord, des
## autres structures et du joueur. IDENTITY si rien.
func near_objectives_place(planet: Node3D) -> Transform3D:
	var objectives := get_tree().get_nodes_in_group("objectives").filter(
			func(o): return o.health == null or not o.health.is_dead())
	if objectives.is_empty():
		return Transform3D.IDENTITY
	var space := planet.get_world_3d().direct_space_state
	var center := planet.global_position
	var best := Transform3D.IDENTITY
	for attempt in 48:
		var o: Node3D = objectives[randi() % objectives.size()]
		var up := (o.global_position - center).normalized()
		var r := (o.global_position - center).length()
		var side := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD).normalized()
		side = side.rotated(up, randf() * TAU)
		var a := randf_range(structure_min_distance, structure_max_distance) / r
		var dir := (up * cos(a) + side * sin(a)).normalized()
		var q := PhysicsRayQueryParameters3D.create(center + dir * (r + 40.0), center + dir * (r - 30.0),
				CollisionLayers.MONDE | CollisionLayers.STRUCTURES_ENNEMIES)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		var fwd := side.cross(dir).normalized()
		var place := Transform3D(Basis(fwd.cross(dir), dir, -fwd).orthonormalized(), hit.position)
		if best == Transform3D.IDENTITY:
			best = place
		if not planet.is_ancestor_of(hit.collider):
			continue  # un rocher, un bâtiment, une autre structure
		if _place_is_clear(hit.position):
			return place
	return best


func _place_is_clear(pos: Vector3) -> bool:
	for o in get_tree().get_nodes_in_group("objectives"):
		var orad: float = o.get_radius() if o.has_method("get_radius") else 3.0
		var od := (o as Node3D).global_position.distance_to(pos)
		if od < structure_min_distance or od < orad + structure_clearance:
			return false  # trop près d'un bâtiment de la base, pas seulement de celui visé
	for s in get_tree().get_nodes_in_group("enemy_structures"):
		if (s as Node3D).global_position.distance_to(pos) < structure_clearance:
			return false
	for p in get_tree().get_nodes_in_group("players"):
		if (p as Node3D).global_position.distance_to(pos) < structure_clearance:
			return false
	return true
