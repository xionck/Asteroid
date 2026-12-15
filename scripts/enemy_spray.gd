extends EnemyRanged
## Ennemi Spray (docs/conception.md §5) : contrôle la zone devant lui. De près,
## il crache une gerbe de projectiles courts en éventail (`pellets` projectiles
## sur `spread_deg` degrés), en plusieurs salves. Il tourne lentement et sa
## visée se fige pendant l'annonce : le contourner ou l'attaquer de côté.

@export var pellets := 5          ## projectiles par salve
@export var spread_deg := 50.0    ## ouverture totale de l'éventail (degrés)


func _fire_salvo(n: int) -> void:
	# Chaque salve est un peu décalée : la gerbe balaie au lieu de répéter les
	# mêmes trous.
	var shift := (n % 2) * 0.5 - 0.25
	for i in pellets:
		var k := (i + 0.5 + shift) / pellets - 0.5   # -0.5..0.5
		fire_projectile(_aim, k * spread_deg)
