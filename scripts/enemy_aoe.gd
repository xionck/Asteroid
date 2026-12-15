extends EnemyRanged
## Ennemi AOE (docs/conception.md §5) : lent et résistant, il menace surtout les
## objectifs (petite portée d'agro). Il marque une zone au sol sur sa cible ;
## elle explose `zone_delay` s plus tard et blesse tout ce qui est dedans
## (joueur, objectifs). Pas besoin de ligne de tir : il « lance » par-dessus.
## Contre-jeu : sortir de la zone, et le tuer en priorité.

const ZONE := preload("res://scenes/aoe_zone.tscn")

@export var zone_radius := 4.0    ## rayon de la zone (m)
@export var zone_delay := 1.5     ## temps entre le marquage et l'explosion (s)


func _can_hit(_point: Vector3) -> bool:
	return true


func _fire_salvo(_n: int) -> void:
	var z := ZONE.instantiate()
	z.radius = zone_radius
	z.delay = zone_delay
	z.damage = data.damage if data else 20.0
	z.source = self
	get_parent().add_child(z)
	z.place(planet, _aim)
