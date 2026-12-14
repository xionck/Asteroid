extends PlanetWalker
## Un ennemi très simple : il avance tout seul et tourne un peu,
## donc il fait le tour de la planète en boucle.
## Il a des PV (nœud Health) et meurt sous les balles (nœud Hurtbox).
## Sera remplacé par enemy_base.gd + EnemyData (voir docs/conception.md §5).

@export var auto_turn := 0.2  ## 0 = tout droit (grand cercle), >0 = tourne un peu (vers la droite)


func _ready() -> void:
	super()
	var health := get_node_or_null("Health") as Health
	if health:
		health.died.connect(_on_died)


func _get_move_input() -> Vector2:
	return Vector2(0.0, 1.0)  # pas de pas de côté, avance tout droit


func _get_turn_angle(delta: float) -> float:
	return -auto_turn * turn_speed * delta


func _on_died(_source: Node) -> void:
	queue_free()
