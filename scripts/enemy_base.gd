class_name EnemyBase
extends PlanetWalker
## Base commune des ennemis (docs/conception.md §5) : statistiques lues dans
## `data` (EnemyData), PV (nœud Health), cible actuelle, rotation vers la
## cible sur la sphère, mort.
## Les types d'ennemis (enemy_melee.gd…) héritent de ce script et décident
## quoi faire de leur cible.

## Émis juste avant de disparaître, quand l'ennemi meurt.
signal killed(enemy: EnemyBase)

## Statistiques du type. Vide = on garde les valeurs de la scène.
@export var data: EnemyData
@export var telegraph_color := Color(1.0, 1.0, 0.85)  ## lueur de l'annonce
## Contournement : bloqué contre un obstacle (rocher, bâtiment) pendant
## l'approche, il longe l'obstacle du côté de la cible jusqu'à ce que le
## chemin soit libre sur `detour_clear_distance` m, au plus `detour_time` s.
@export var detour_time := 3.0
@export var detour_clear_distance := 6.0
## Écartement : un autre ennemi à moins de `separation_radius` m (à plat) le
## pousse de côté, pour qu'ils ne fassent pas la queue l'un derrière l'autre.
@export var separation_radius := 3.0
## Force de cet écartement (0 = aucun, 1 = pas de côté à pleine vitesse).
@export_range(0.0, 2.0) var separation_strength := 1.0

var target: Node3D = null   # ce que l'ennemi poursuit : un objectif ou un joueur
var health: Health = null
var _aggro_player: Node3D = null   # joueur qui l'a touché récemment
var _aggro_left := 0.0             # temps restant de cette agro (s)
var _visual: Node3D = null
var _materials: Array[StandardMaterial3D] = []
var _detour_dir := Vector3.ZERO    # direction du contournement (monde)
var _detour_left := 0.0            # temps de contournement restant (s)


func _ready() -> void:
	super()
	health = get_node_or_null("Health") as Health
	if data:
		var variation := randf_range(-data.speed_variation, data.speed_variation)
		move_speed = data.move_speed * (1.0 + variation)
		turn_speed = data.turn_speed
		if health:
			health.max_hp = data.max_hp
			health.hp = data.max_hp
	if health:
		health.died.connect(_on_died)
		health.damaged.connect(_on_damaged)
	_visual = get_node_or_null("Visuel") as Node3D
	# Matériaux propres à cet ennemi (pour faire clignoter lui seul) ; le corps
	# prend la couleur du type.
	if _visual:
		for m in _visual.find_children("*", "MeshInstance3D", true, false):
			var mi := m as MeshInstance3D
			var mat := mi.get_active_material(0) as StandardMaterial3D
			if mat:
				mat = mat.duplicate()
				if data and mi.name == "Corps":
					mat.albedo_color = data.color
				mi.material_override = mat
				_materials.append(mat)


## Lueur de l'annonce : 0 = éteinte, 1 = pleine.
func _set_glow(amount: float) -> void:
	for mat in _materials:
		mat.emission_enabled = amount > 0.0
		mat.emission = telegraph_color
		mat.emission_energy_multiplier = amount * 3.0


## Bloqué contre un mur (pas un autre perso) : on longe le mur du côté de
## `point`, jusqu'à ce que le chemin vers lui soit libre sur
## `detour_clear_distance` m (au plus `detour_time` s). `allowed` = faux : pas de
## nouveau contournement (en recul, ou contre le bâtiment qu'on attaque).
func _update_detour(delta: float, point: Vector3, allowed := true) -> void:
	if _detour_left > 0.0:
		_detour_left = maxf(_detour_left - delta, 0.0)
		if target and detour_time - _detour_left > 0.2 and _path_clear(point):
			_detour_left = 0.0
	if target == null or not is_on_wall() or not allowed:
		return
	for k in get_slide_collision_count():
		var c := get_slide_collision(k)
		if c.get_collider() is CharacterBody3D:
			return  # un autre perso (le joueur, un ennemi) : pas un obstacle à contourner
	var up := get_up()
	var n := get_wall_normal()
	n = (n - up * n.dot(up)).normalized()
	var along := n.cross(up).normalized()
	# Côté de la cible ; une fois parti d'un côté, on le garde (sinon, face au
	# mur, il hésiterait entre les deux à chaque frame).
	var to := point - global_position
	var side := along.dot(_detour_dir) if _detour_left > 0.0 else along.dot(to)
	if side < 0.0:
		along = -along
	_detour_dir = (along + n * 0.1).normalized()
	if _detour_left <= 0.0:
		_detour_left = detour_time


## Le chemin droit vers `point` est-il libre (pas de mur) sur les prochains
## detour_clear_distance m ? Rayon à hauteur du corps, sur la couche monde.
func _path_clear(point: Vector3) -> bool:
	var up := get_up()
	var to := point - global_position
	to = (to - up * to.dot(up)).normalized()
	var from := global_position + up * 0.5
	var query := PhysicsRayQueryParameters3D.create(from, from + to * detour_clear_distance, CollisionLayers.MONDE, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Rotation de ce frame pendant un contournement (0 s'il n'y en a pas).
func _detour_turn(delta: float) -> float:
	return turn_toward(global_position + _detour_dir * 10.0, delta)


## Pas de côté (-1..1, entrée x de _get_move_input) qui l'écarte des autres
## ennemis à moins de `separation_radius` m. Ceux en passage libre (is_ghost)
## sont ignorés : on les traverse.
func _separation_strafe() -> float:
	if separation_strength <= 0.0:
		return 0.0
	var up := get_up()
	var fwd := -global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var right := fwd.cross(up)
	var push := 0.0
	for e in get_tree().get_nodes_in_group("enemies"):
		if e == self or not (e is Node3D):
			continue
		if e.has_method("is_ghost") and e.is_ghost():
			continue
		var away: Vector3 = global_position - (e as Node3D).global_position
		away -= up * away.dot(up)
		var d := away.length()
		if d >= separation_radius:
			continue
		var side := away.dot(right) / maxf(d, 0.001)
		if absf(side) < 0.2:
			# Pile devant ou derrière : on choisit un côté fixe propre à la paire,
			# pour que les deux ne partent pas du même côté.
			side = 1.0 if get_instance_id() > e.get_instance_id() else -1.0
		push += side * (1.0 - d / separation_radius)
	return clampf(push * separation_strength * 2.0, -1.0, 1.0)


## Pour les tireurs : la ligne
## de tir vers `point` est-elle dégagée du décor ? (Le bâtiment visé compte
## comme dégagé.) `from_height` = hauteur de départ au-dessus de l'origine.
func has_line_of_fire(point: Vector3, from_height := 0.3) -> bool:
	var up := get_up()
	var from := global_position + up * from_height
	var query := PhysicsRayQueryParameters3D.create(from, point, CollisionLayers.MONDE, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return true
	return target != null and target.has_method("owns_body") and target.owns_body(hit.collider)


func _physics_process(delta: float) -> void:
	_aggro_left = maxf(_aggro_left - delta, 0.0)
	super(delta)


## Choisit la cible (docs/conception.md §2) :
##   1. le joueur qui l'a touché il y a moins de `aggro_time` s ;
##   2. sinon un joueur à moins de `aggro_range` m ;
##   3. sinon l'objectif intact le plus proche ;
##   4. sans objectif (scènes de test), le joueur vivant le plus proche.
func find_target() -> Node3D:
	if _aggro_left > 0.0 and is_target_alive(_aggro_player):
		return _aggro_player
	var player := _nearest(get_tree().get_nodes_in_group("players"))
	var aggro := data.aggro_range if data else 12.0
	if player and global_position.distance_to(player.global_position) <= aggro:
		return player
	var objective := _nearest(get_tree().get_nodes_in_group("objectives"))
	return objective if objective else player


## Le plus proche des nœuds encore en vie (ou intacts) de la liste.
func _nearest(nodes: Array) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for n in nodes:
		if not is_target_alive(n):
			continue
		var d := distance_to_target(n)
		if d < best_d:
			best_d = d
			best = n
	return best


## Vrai si `t` existe encore et n'est ni mort ni détruit.
func is_target_alive(t: Node) -> bool:
	if t == null or not is_instance_valid(t) or not t.is_inside_tree():
		return false
	var h := t.get_node_or_null("Health") as Health
	return h == null or not h.is_dead()


## Distance (m) jusqu'au bord de `t` : centre à centre pour un perso, au bord du
## bâtiment pour un objectif (qui a get_radius()).
func distance_to_target(t: Node3D = target) -> float:
	if t == null:
		return INF
	var r: float = t.get_radius() if t.has_method("get_radius") else 0.0
	return maxf(global_position.distance_to(t.global_position) - r, 0.0)


## Touché par un joueur : il se tourne vers lui pendant `aggro_time` s.
func _on_damaged(_amount: float, source: Node) -> void:
	if source is Node3D and source.is_in_group("players"):
		_aggro_player = source
		_aggro_left = data.aggro_time if data else 5.0


## Angle (radians, + = vers la gauche) entre notre avant et la direction de
## `point`, mesuré à plat sur la surface de la lune.
func angle_to_point(point: Vector3) -> float:
	var up := get_up()
	var fwd := -global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var to := point - global_position
	to = to - up * to.dot(up)
	if to.length_squared() < 0.0001:
		return 0.0
	return atan2(fwd.cross(to).dot(up), fwd.dot(to))


## Rotation de ce frame pour se tourner vers `point`, limitée par turn_speed.
func turn_toward(point: Vector3, delta: float) -> float:
	var a := angle_to_point(point)
	var step := turn_speed * delta
	return clampf(a, -step, step)


func _on_died(_source: Node) -> void:
	killed.emit(self)
	queue_free()
