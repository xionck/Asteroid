extends EnemyRanged
## Ennemi Tireur (docs/conception.md §5) : reste à distance moyenne de sa cible
## et lui tire dessus un projectile lent et bien visible à la fois, après une
## courte annonce. Il vise où la cible ÉTAIT (pas d'anticipation) : un pas de
## côté pendant que le projectile vole suffit à l'esquiver.


func _fire_salvo(_n: int) -> void:
	fire_projectile(_aim)
