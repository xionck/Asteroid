class_name PlanetWalker
extends CharacterBody3D
## Script de BASE partagé par le joueur et les ennemis.
## Il s'occupe de tout ce qui concerne la planète :
##   1. la gravité tire vers le centre de la planète ;
##   2. le personnage se tourne pour avoir "les pieds" vers la planète ;
##   3. il avance sur la surface (dans le plan tangent).
## Les scripts enfants (player.gd, enemy.gd) disent seulement
## "où aller" en redéfinissant les fonctions _get_... ci-dessous.

## La planète autour de laquelle on marche. Si vide, on prend
## le premier nœud du groupe "planets".
@export var planet: Node3D
@export var move_speed := 8.0        ## vitesse de marche avant/arrière (m/s)
@export var strafe_speed := 6.0      ## vitesse du pas de côté (m/s)
@export var turn_speed := 2.5        ## vitesse de rotation (radians/s), utilisée par les ennemis
@export var gravity_strength := 20.0 ## force de la gravité (m/s²)

@export_group("Inertie")
## Accélération avant/arrière (m/s²). Plus c'est petit, plus le démarrage est lent.
@export var acceleration := 20.0
## Freinage avant/arrière (m/s²) : quand on lâche la touche ou qu'on change de sens.
@export var deceleration := 25.0
## Accélération du pas de côté (m/s²).
@export var strafe_acceleration := 18.0
## Freinage du pas de côté (m/s²).
@export var strafe_deceleration := 22.0
## Contrôle en l'air (0 = aucun, 1 = comme au sol). Multiplie les valeurs ci-dessus.
@export_range(0.0, 1.0) var air_control := 0.4


func _ready() -> void:
	if planet == null:
		planet = get_tree().get_first_node_in_group("planets")
	# Aide à rester "collé" au sol quand la surface est courbe.
	floor_snap_length = 0.5


## À redéfinir dans les scripts enfants.
## Retourne Vector2(pas_de_côté, avancer) :
##   x = -1 (gauche) .. 1 (droite), y = -1 (reculer) .. 1 (avancer)
func _get_move_input() -> Vector2:
	return Vector2.ZERO


## Angle (radians) dont on tourne ce frame. Positif = vers la gauche.
func _get_turn_angle(_delta: float) -> float:
	return 0.0


## Multiplicateur de vitesse (ex. 1.6 pendant un sprint).
func _get_speed_multiplier() -> float:
	return 1.0


## Vitesse verticale à ajouter ce frame (ex. un saut). 0 = rien.
func _get_jump_speed() -> float:
	return 0.0


## Directions utiles, calculées à chaque frame (le joueur s'en sert pour tirer).
func get_up() -> Vector3:
	return (global_position - planet.global_position).normalized()


func _physics_process(delta: float) -> void:
	if planet == null:
		return

	# 1) "Le haut" = la direction qui part du centre de la planète vers nous.
	var up := get_up()
	up_direction = up  # indispensable pour que is_on_floor() marche

	# 2) On garde notre direction "avant", mais aplatie sur la surface
	#    (on enlève la partie qui pointe vers le haut).
	var forward := -global_basis.z
	forward = forward - up * forward.dot(up)
	if forward.length_squared() < 0.0001:
		# Cas rare : on regardait pile vers le haut/bas. On choisit un autre axe.
		forward = up.cross(Vector3.RIGHT)
		if forward.length_squared() < 0.0001:
			forward = up.cross(Vector3.FORWARD)
	forward = forward.normalized()

	# 3) On tourne autour de l'axe "haut".
	forward = forward.rotated(up, _get_turn_angle(delta)).normalized()

	# 4) On oriente le corps : -Z vers l'avant, +Y vers le haut (pieds vers la planète).
	global_basis = Basis.looking_at(forward, up)

	# 5) Vitesse = partie "verticale" (gravité, saut) + partie "horizontale" (marche).
	var vertical_speed := velocity.dot(up)
	if is_on_floor():
		vertical_speed = max(vertical_speed, 0.0)
		var jump := _get_jump_speed()
		if jump > 0.0:
			vertical_speed = jump
	vertical_speed -= gravity_strength * delta

	# 6) Inertie : la vitesse horizontale ne saute pas à la valeur voulue, elle
	#    s'en rapproche à chaque frame (accélération / freinage). Elle est gardée
	#    dans le monde : si on tourne, l'élan continue dans l'ancienne direction
	#    puis se réaligne petit à petit.
	var input := _get_move_input()
	var right := forward.cross(up)  # la direction "à droite" du perso
	var boost := _get_speed_multiplier()
	var horizontal := velocity - up * velocity.dot(up)  # élan actuel, à plat sur le sol
	var cur_fwd := horizontal.dot(forward)
	var cur_side := horizontal.dot(right)
	var control := 1.0 if is_on_floor() else air_control
	var new_fwd := _approach(cur_fwd, input.y * move_speed * boost,
		acceleration * control, deceleration * control, delta)
	var new_side := _approach(cur_side, input.x * strafe_speed * boost,
		strafe_acceleration * control, strafe_deceleration * control, delta)
	velocity = forward * new_fwd + right * new_side + up * vertical_speed
	move_and_slide()


## Rapproche `current` de `target` : avec `accel` si on prend de la vitesse dans
## le même sens, sinon avec `decel` (on lâche la touche, on ralentit ou on
## repart dans l'autre sens).
func _approach(current: float, target: float, accel: float, decel: float, delta: float) -> float:
	var speeding_up := absf(target) > absf(current) and current * target >= 0.0
	return move_toward(current, target, (accel if speeding_up else decel) * delta)
