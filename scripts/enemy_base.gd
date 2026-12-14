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

var target: Node3D = null   # ce que l'ennemi poursuit (le joueur pour l'instant)
var health: Health = null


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


## Choisit la cible : le joueur vivant le plus proche. Les objectifs à
## protéger viendront à l'étape 3 de la feuille de route.
func find_target() -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for p in get_tree().get_nodes_in_group("players"):
		var h := p.get_node_or_null("Health") as Health
		if h and h.is_dead():
			continue
		var d := global_position.distance_to(p.global_position)
		if d < best_d:
			best_d = d
			best = p
	return best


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
