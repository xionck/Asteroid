extends PlanetWalker
## Un ennemi très simple : il avance tout seul et tourne un peu,
## donc il fait le tour de la planète en boucle.
## Plus tard, on pourra le faire viser le joueur à la place.

@export var auto_turn := 0.2  ## 0 = tout droit (grand cercle), >0 = tourne un peu (vers la droite)


func _get_move_input() -> Vector2:
	return Vector2(0.0, 1.0)  # pas de pas de côté, avance tout droit


func _get_turn_angle(delta: float) -> float:
	return -auto_turn * turn_speed * delta
