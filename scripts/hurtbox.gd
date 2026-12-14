class_name Hurtbox
extends Area3D
## Zone qui reçoit les coups (projectiles, attaques au contact, zones AOE) et
## les relaie vers un composant Health. Elle ne détecte rien elle-même : ce
## sont les projectiles et les attaques qui la trouvent.
##
## Mettre la Hurtbox sur la couche de son propriétaire (joueur, ennemis,
## objectifs ou structures ennemies), avec une CollisionShape3D en enfant.

## Les PV à toucher. Vide = le nœud « Health » frère (même parent).
@export var health: Health
## Multiplicateur de dégâts de cette zone (ex. 2 pour un point faible).
@export var damage_multiplier := 1.0


func _ready() -> void:
	monitoring = false
	monitorable = true
	collision_mask = 0
	if health == null:
		health = get_parent().get_node_or_null("Health") as Health
	if health == null:
		push_warning("Hurtbox %s : aucun Health trouvé." % get_path())


## Le corps à qui appartient cette zone (le joueur, l'ennemi…).
func get_owner_body() -> Node:
	return get_parent()


## Applique un coup. Retourne les dégâts réellement infligés.
func hit(amount: float, source: Node = null) -> float:
	if health == null:
		return 0.0
	return health.take_damage(amount * damage_multiplier, source)
