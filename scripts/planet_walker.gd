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
## Couches considérées comme « le sol » par les rayons (pente, pose au démarrage) :
## le monde seulement, pour ne pas prendre un autre personnage pour le sol.
@export_flags_3d_physics var ground_mask := CollisionLayers.MONDE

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
## Élan vers le haut gardé en montant une pente (0 = reste collé au sol,
## 1 = trajectoire physique). Quand le sol redescend d'un coup (rebord de
## cratère, bosse) et qu'on va vite, cet élan fait décoller.
@export_range(0.0, 1.5) var slope_launch := 1.0

@export_group("Apparition")
## Au démarrage, on pose le perso sur le sol de la planète (le sol a du relief :
## il n'est pas à la même distance du centre partout).
@export var snap_to_ground := true
## Hauteur de l'origine du perso au-dessus du sol, après le placement (m).
@export var spawn_height := 1.0

@export_group("Pente")
## Le nœud visuel (ex. le robot) qui s'incline pour épouser le sol. Vide = rien
## ne penche. Seul le visuel penche : la collision et la caméra restent droites.
@export var slope_visual: Node3D
## Demi-largeur et demi-longueur de l'empreinte au sol (m) : on sonde le sol à
## ces 4 points (gauche, droite, avant, arrière) pour trouver sa pente.
@export var slope_footprint := Vector2(0.8, 0.7)
## Rapidité avec laquelle le visuel suit la pente (plus grand = plus réactif).
@export var slope_smoothing := 10.0
## Inclinaison maximale du visuel (degrés).
@export_range(0.0, 90.0) var slope_max_tilt_deg := 40.0

var _snapped := false
var _ground_normal := Vector3.ZERO  # normale du sol lissée, dans le monde
var _visual_rest := Transform3D.IDENTITY  # transformation de départ du visuel
var _ground_rise_speed := 0.0  # vitesse à laquelle le sol nous a fait monter (m/s)


func _ready() -> void:
	if planet == null:
		planet = get_tree().get_first_node_in_group("planets")
	# Aide à rester "collé" au sol quand la surface est courbe.
	floor_snap_length = 0.5
	if slope_visual:
		_visual_rest = slope_visual.transform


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


## Gravité à appliquer ce frame (m/s²). Par défaut `gravity_strength` ; le
## joueur l'augmente quand il va vite (sprint), pour rester près du sol.
func _get_gravity() -> float:
	return gravity_strength


## Vitesse verticale à ajouter ce frame (ex. un saut). 0 = rien.
func _get_jump_speed() -> float:
	return 0.0


## Directions utiles, calculées à chaque frame (le joueur s'en sert pour tirer).
func get_up() -> Vector3:
	return (global_position - planet.global_position).normalized()


func _physics_process(delta: float) -> void:
	if planet == null:
		return
	if not _snapped:
		_snapped = true
		if snap_to_ground:
			_snap_to_ground()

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
		# Godot fait glisser le perso le long des pentes sans lui donner de vitesse
		# vers le haut : on la lui rend, pour qu'il garde son élan au sommet.
		vertical_speed = max(vertical_speed, _ground_rise_speed * slope_launch, 0.0)
		var jump := _get_jump_speed()
		if jump > 0.0:
			vertical_speed = jump
	vertical_speed -= _get_gravity() * delta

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
	var radius_before := global_position.distance_to(planet.global_position)
	move_and_slide()
	# Montée réelle due au sol ce frame (0 en l'air : là, c'est la gravité qui décide).
	_ground_rise_speed = 0.0
	if is_on_floor() and delta > 0.0:
		_ground_rise_speed = (global_position.distance_to(planet.global_position) - radius_before) / delta

	# 7) Le visuel penche pour épouser le sol.
	_update_slope_tilt(delta)


## Incline `slope_visual` selon la pente du sol sous le perso. On lance 4 rayons
## vers le bas (gauche, droite, avant, arrière) : les 2 diagonales entre les
## points touchés définissent le plan du sol, comme un rover posé sur ses roues.
## En l'air (ou si un rayon ne touche rien), on revient doucement à la verticale.
func _update_slope_tilt(delta: float) -> void:
	if slope_visual == null:
		return
	var up := get_up()
	var target := up
	var n := _probe_ground_normal(up)
	if n != Vector3.ZERO:
		target = n
		var max_tilt := deg_to_rad(slope_max_tilt_deg)
		var tilt := up.angle_to(target)
		if tilt > max_tilt:
			target = up.slerp(target, max_tilt / tilt).normalized()
	if _ground_normal == Vector3.ZERO:
		_ground_normal = target
	var t := 1.0 - exp(-slope_smoothing * delta)
	_ground_normal = _ground_normal.slerp(target, t).normalized()

	# Rotation qui amène le "haut" du corps sur la normale du sol (en local).
	var local_n := (global_basis.inverse() * _ground_normal).normalized()
	var tilt_rot := Basis(Quaternion(Vector3.UP, local_n))
	slope_visual.transform = Transform3D(tilt_rot * _visual_rest.basis, tilt_rot * _visual_rest.origin)


## Normale du sol sous le perso (Vector3.ZERO si un des rayons ne touche rien).
func _probe_ground_normal(up: Vector3) -> Vector3:
	var fwd := -global_basis.z
	var right := fwd.cross(up)
	var space := get_world_3d().direct_space_state
	var points: Array[Vector3] = []
	for offset in [right * slope_footprint.x, -right * slope_footprint.x,
			fwd * slope_footprint.y, -fwd * slope_footprint.y]:
		var base: Vector3 = global_position + offset
		var query := PhysicsRayQueryParameters3D.create(base + up * 1.0, base - up * 2.5,
			ground_mask, [get_rid()])
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return Vector3.ZERO
		points.append(hit.position)
	# (droite - gauche) × (avant - arrière) = le "haut" du plan.
	var n := (points[0] - points[1]).cross(points[2] - points[3])
	if n.length_squared() < 0.000001:
		return Vector3.ZERO
	n = n.normalized()
	return n if n.dot(up) > 0.0 else -n


## Lance un rayon depuis l'espace vers le centre de la planète et pose le perso
## à `spawn_height` au-dessus du premier sol touché. Fait au premier frame
## physique (dans _ready, les collisions ne sont pas encore prêtes).
func _snap_to_ground() -> void:
	var up := get_up()
	var center := planet.global_position
	var from := center + up * (global_position.distance_to(center) + 50.0)
	var query := PhysicsRayQueryParameters3D.create(from, center, ground_mask, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	global_position = hit.position + up * spawn_height
	velocity = Vector3.ZERO


## Rapproche `current` de `target` : avec `accel` si on prend de la vitesse dans
## le même sens, sinon avec `decel` (on lâche la touche, on ralentit ou on
## repart dans l'autre sens).
func _approach(current: float, target: float, accel: float, decel: float, delta: float) -> float:
	var speeding_up := absf(target) > absf(current) and current * target >= 0.0
	return move_toward(current, target, (accel if speeding_up else decel) * delta)
