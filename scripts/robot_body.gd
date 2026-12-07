class_name RobotBody
extends Node3D
## Le robot du joueur, construit PIÈCE PAR PIÈCE pour la customisation.
##
## Chaque pièce est rangée dans une "rubrique" (un socket = un Node3D vide
## placé au point d'attache). Pour changer une pièce, on remplace l'enfant
## du socket par une autre scène : `set_part("Propulseur", ma_scene)`.
##
## Hiérarchie : les pièces fixées au corps (propulseur, antenne, bras) sont
## des enfants du socket Corps, elles suivent donc le corps.
##
##   Base                   (pivote pour suivre le déplacement)
##     Chassis              (plateforme + amortisseurs)
##     Roues/AvantGauche ... (6 sockets, même modèle de roue)
##   Corps                  (la tête : regarde toujours devant le joueur)
##     Propulseur (arrière)
##     Antenne
##     BrasGauche
##       ArmeGauche   (tir principal)
##     BrasDroit
##       ArmeDroite   (tir secondaire)
##
## Une arme est une scène dont l'origine est le point d'attache et qui
## contient un Marker3D nommé "Muzzle" (le bout du canon).

## Rayon de la roue (m, avant mise à l'échelle) pour l'animation.
@export var wheel_radius := 0.38
## Vitesse à laquelle la base (châssis + roues) se tourne vers le déplacement (radians/s).
@export var base_turn_speed := 8.0
## En dessous de cette vitesse (m/s), on considère que le robot est à l'arrêt.
@export var base_min_speed := 0.5
## Si vrai, la base peut rouler en marche arrière au lieu de faire demi-tour.
@export var base_allow_reverse := true
## Braquage maximal des roues avant/arrière quand la base tourne (degrés).
@export var max_steer_deg := 35.0
## Rapidité avec laquelle les roues prennent leur angle de braquage.
@export var steer_smoothing := 12.0

## Chemin de chaque rubrique (nom court → socket).
const SLOTS := {
	"Chassis": "Base/Chassis",
	"Corps": "Corps",
	"Propulseur": "Corps/Propulseur",
	"Antenne": "Corps/Antenne",
	"BrasGauche": "Corps/BrasGauche",
	"BrasDroit": "Corps/BrasDroit",
	"ArmeGauche": "Corps/BrasGauche/ArmeGauche",
	"ArmeDroite": "Corps/BrasDroit/ArmeDroite",
}

var _last_position := Vector3.ZERO
var _base_forward := Vector3.ZERO  # direction de la base, dans le monde
var _base_turn_rate := 0.0  # vitesse de rotation de la base ce frame (rad/s, + = gauche)
var _wheel_rest := {}  # socket de roue -> sa transformation de départ (sans braquage)
var _wheel_steer := {}  # socket de roue -> angle de braquage actuel
var _arm_rest := {}  # socket de bras -> sa transformation de départ (sans visée)


func _ready() -> void:
	_last_position = global_position
	_base_forward = -($Base as Node3D).global_basis.z.normalized()
	for socket in $Base/Roues.get_children():
		_wheel_rest[socket] = socket.transform
		_wheel_steer[socket] = 0.0
	for arm in [$Corps/BrasGauche, $Corps/BrasDroit]:
		_arm_rest[arm] = arm.transform


## Lève (angle > 0) ou baisse les bras, et donc les armes, de `pitch` radians
## par rapport à l'horizontale : montre au joueur la hauteur de son tir.
func set_aim_pitch(pitch: float) -> void:
	for arm in _arm_rest:
		var rest: Transform3D = _arm_rest[arm]
		arm.transform = Transform3D(Basis(Vector3.RIGHT, pitch) * rest.basis, rest.origin)


## Remplace la pièce d'une rubrique. `slot` = une clé de SLOTS, ou "Roues"
## pour changer les 6 roues d'un coup.
func set_part(slot: String, scene: PackedScene) -> void:
	if slot == "Roues":
		for socket in $Base/Roues.get_children():
			_replace_in(socket, scene)
		return
	if not SLOTS.has(slot):
		push_error("Rubrique inconnue : %s" % slot)
		return
	_replace_in(get_node(SLOTS[slot]), scene)


## Retourne la pièce actuellement montée dans une rubrique (ou null).
func get_part(slot: String) -> Node3D:
	var socket: Node = $Base/Roues.get_child(0) if slot == "Roues" else get_node(SLOTS[slot])
	for child in socket.get_children():
		if child.has_meta("robot_part"):
			return child
	return null


## Bout du canon de l'arme montée dans `slot` ("ArmeGauche" ou "ArmeDroite").
## Si l'arme n'a pas de Muzzle (ou s'il n'y a pas d'arme), on renvoie le socket.
func get_muzzle(slot: String) -> Node3D:
	var weapon := get_part(slot)
	if weapon and weapon.has_node("Muzzle"):
		return weapon.get_node("Muzzle")
	return get_node(SLOTS[slot])


func _replace_in(socket: Node, scene: PackedScene) -> void:
	# On enlève uniquement la pièce, pas les sockets enfants (ex. Corps garde Propulseur...).
	for child in socket.get_children():
		if child.has_meta("robot_part"):
			socket.remove_child(child)  # retiré tout de suite pour que get_part() voie la nouvelle
			child.queue_free()
	if scene == null:
		return
	var part := scene.instantiate()
	part.set_meta("robot_part", true)
	socket.add_child(part)


func _physics_process(delta: float) -> void:
	# En physique : le joueur bouge pendant _physics_process, on lit donc son
	# déplacement au même rythme (sinon certains frames verraient 0 mouvement).
	var moved := global_position - _last_position
	_last_position = global_position
	var up := global_basis.y.normalized()
	moved -= up * moved.dot(up)  # on garde seulement le déplacement sur le sol
	_orient_base(moved, up, delta)

	# Fait tourner les roues selon la distance parcourue dans l'axe de la base.
	var forward: Vector3 = -$Base.global_basis.z.normalized()
	var radius := wheel_radius * global_basis.get_scale().x
	var angle := moved.dot(forward) / radius
	var speed := moved.dot(forward) / delta if delta > 0.0 else 0.0
	_steer_wheels(speed, delta)
	for socket in $Base/Roues.get_children():
		# Les roues de gauche sont tournées de 180°, leur axe X est inversé.
		var side: float = signf(socket.transform.basis.x.x)
		for wheel in socket.get_children():
			wheel.rotate_x(-angle * side)


## La tête (Corps) suit le robot, donc regarde toujours devant le joueur.
## La base (châssis + roues) garde sa propre direction dans le monde :
##   - à l'arrêt, elle ne bouge pas (si le joueur tourne sur place, seule la tête tourne) ;
##   - en mouvement, elle pivote vers la direction du déplacement. Comme un vrai
##     rover, elle peut rouler en marche arrière : elle prend le sens (avant ou
##     arrière) le plus proche de sa direction actuelle, donc reculer ne la fait
##     pas faire demi-tour.
func _orient_base(moved: Vector3, up: Vector3, delta: float) -> void:
	# On remet la direction mémorisée à plat sur le sol actuel (la planète est ronde).
	var fwd := _base_forward - up * _base_forward.dot(up)
	if fwd.length_squared() < 0.0001:
		fwd = -global_basis.z
	fwd = fwd.normalized()

	var step := 0.0
	if delta > 0.0 and moved.length() / delta > base_min_speed:
		var target := moved.normalized()
		if base_allow_reverse and fwd.dot(target) < 0.0:
			target = -target  # marche arrière plutôt que demi-tour
		var diff := fwd.signed_angle_to(target, up)
		step = clampf(diff, -base_turn_speed * delta, base_turn_speed * delta)
		fwd = fwd.rotated(up, step).normalized()
	_base_forward = fwd
	_base_turn_rate = step / delta if delta > 0.0 else 0.0

	# Direction voulue → rotation locale de Base autour de son axe Y.
	var local_fwd := global_basis.inverse() * fwd
	$Base.rotation.y = atan2(-local_fwd.x, -local_fwd.z)


## Braquage façon voiture : les roues avant s'orientent vers le virage, les roues
## arrière à l'opposé (comme un rover à 4 roues directrices), celles du milieu
## restent presque droites. L'angle vient de la géométrie du virage :
##   tan(braquage) = vitesse_de_rotation × distance_au_centre / vitesse
## donc plus on tourne serré (ou lentement), plus les roues braquent.
func _steer_wheels(speed: float, delta: float) -> void:
	var max_steer := deg_to_rad(max_steer_deg)
	var scale_factor := global_basis.get_scale().x
	var t := 1.0 - exp(-steer_smoothing * delta)
	for socket in _wheel_rest:
		var rest: Transform3D = _wheel_rest[socket]
		# Distance de la roue au milieu, vers l'avant (+ = roue avant).
		var arm := -rest.origin.z * scale_factor
		var target := 0.0
		if absf(_base_turn_rate) > 0.01:
			if absf(speed) < 0.05:
				target = signf(_base_turn_rate * arm) * max_steer  # pivot sur place
			else:
				target = atan(_base_turn_rate * arm / speed)
		target = clampf(target, -max_steer, max_steer)
		_wheel_steer[socket] = lerpf(_wheel_steer[socket], target, t)
		# Le braquage tourne autour de l'axe vertical, avant la rotation de départ
		# (les roues de gauche sont retournées de 180°).
		socket.transform = Transform3D(Basis(Vector3.UP, _wheel_steer[socket]) * rest.basis, rest.origin)
