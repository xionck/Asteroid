extends EnemyBase
## Cible errante : avance toute seule et tourne un peu, donc fait le tour de
## la planète en boucle. Ne fait pas partie du jeu (les vagues amènent les
## vrais ennemis) ; sert de cible mobile aux tests et aux mesures de tir.

@export var auto_turn := 0.2  ## 0 = tout droit (grand cercle), >0 = tourne un peu (vers la droite)


func _get_move_input() -> Vector2:
	return Vector2(0.0, 1.0)  # pas de pas de côté, avance tout droit


func _get_turn_angle(delta: float) -> float:
	return -auto_turn * turn_speed * delta
