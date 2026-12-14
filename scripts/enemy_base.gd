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

var target: Node3D = null   # ce que l'ennemi poursuit : un objectif ou un joueur
var health: Health = null
var _aggro_player: Node3D = null   # joueur qui l'a touché récemment
var _aggro_left := 0.0             # temps restant de cette agro (s)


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
