extends Area3D
## Une balle qui suit la courbure de la planète (elle en fait le tour
## à hauteur constante au lieu de partir tout droit dans l'espace).
## Elle disparaît au bout de `lifetime` secondes, quand elle touche le monde,
## ou quand elle touche une Hurtbox (et lui inflige `damage`).
##
## Couches (bullet.tscn) : projectile du joueur, qui touche le monde, les
## ennemis et les structures ennemies. Pour un projectile ennemi, le tireur
## change collision_layer / collision_mask avant d'ajouter la balle.

var planet: Node3D
var shooter: Node3D
var direction := Vector3.FORWARD  ## direction de départ (tangente à la planète)
var speed := 30.0  ## vitesse le long de la surface (m/s)
var climb_speed := 0.0  ## vitesse de montée (+) ou de descente (-) (m/s) : hauteur du tir
@export var lifetime := 2.0
@export var damage := 1.0  ## dégâts infligés à la Hurtbox touchée

## Rayon de touche contre les cibles (m, dans le monde), plus large que la balle
## visible : la balle reste fine contre le décor mais touche une cible qu'elle
## frôle. 0 = taille visible de la balle. Réglé par le tireur.
var hit_radius := 0.0

var _spent := false  # déjà touché quelque chose (évite de toucher deux fois le même frame)


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	area_entered.connect(_on_area_entered)
	if hit_radius > 0.0:
		_add_hit_zone()


## Zone de touche élargie : ne voit que les Hurtbox (pas le monde), pour ne pas
## s'écraser plus tôt sur le sol ou les rochers.
func _add_hit_zone() -> void:
	var zone := Area3D.new()
	zone.name = "ZoneTouche"
	zone.collision_layer = 0
	zone.collision_mask = collision_mask & ~CollisionLayers.MONDE
	zone.monitorable = false
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = hit_radius / maxf(global_basis.get_scale().x, 0.001)  # la balle est mise à l'échelle
	shape.shape = sphere
	zone.add_child(shape)
	zone.area_entered.connect(_on_area_entered)
	add_child(zone)


func _physics_process(delta: float) -> void:
	lifetime -= delta
	if lifetime <= 0.0 or planet == null:
		queue_free()
		return

	var center := planet.global_position
	var next := step(global_position - center, direction, speed, climb_speed, delta)
	global_position = center + next[0]
	direction = next[1]


## Un pas de trajectoire. `offset` = position par rapport au centre de la
## planète, `direction` = direction de vol. Retourne [nouvel offset, nouvelle
## direction]. Sert aussi au joueur pour tracer la trajectoire du viseur : les
## deux calculs restent ainsi identiques.
static func step(offset: Vector3, direction: Vector3, speed: float, climb_speed: float,
		delta: float) -> Array:
	# On fait "tourner" la balle autour du centre de la planète.
	var r := offset.length()
	var up := offset / r
	direction = (direction - up * direction.dot(up)).normalized()  # reste tangente
	var axis := up.cross(direction).normalized()
	var angle := speed * delta / r  # distance parcourue / rayon = angle
	var new_offset := offset.rotated(axis, angle)
	# Tir vers le haut ou le bas : on change la hauteur (une balle tirée vers le
	# sol finit par le toucher).
	new_offset *= maxf(r + climb_speed * delta, 0.0) / r
	return [new_offset, direction.rotated(axis, angle)]


## Un corps physique : seul le monde arrête la balle. Les corps des personnages
## sont ignorés, c'est leur Hurtbox qui reçoit le coup.
func _on_body_entered(body: Node3D) -> void:
	if _spent or body == shooter:
		return
	if body is CollisionObject3D and not (body.collision_layer & CollisionLayers.MONDE):
		return
	_spent = true
	queue_free()


func _on_area_entered(area: Area3D) -> void:
	if _spent or not (area is Hurtbox):
		return
	var hurtbox := area as Hurtbox
	if hurtbox.get_owner_body() == shooter:
		return
	_spent = true
	# Le tireur a pu mourir pendant le vol de la balle : on ne passe pas un objet libéré.
	hurtbox.hit(damage, shooter if is_instance_valid(shooter) else null)
	queue_free()
