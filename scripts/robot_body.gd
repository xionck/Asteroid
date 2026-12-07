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
##   Chassis                (base + suspensions)
##   Roues/AvantGauche ...  (6 sockets, même modèle de roue)
##   Corps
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

## Chemin de chaque rubrique (nom court → socket).
const SLOTS := {
	"Chassis": "Chassis",
	"Corps": "Corps",
	"Propulseur": "Corps/Propulseur",
	"Antenne": "Corps/Antenne",
	"BrasGauche": "Corps/BrasGauche",
	"BrasDroit": "Corps/BrasDroit",
	"ArmeGauche": "Corps/BrasGauche/ArmeGauche",
	"ArmeDroite": "Corps/BrasDroit/ArmeDroite",
}

var _last_position := Vector3.ZERO


func _ready() -> void:
	_last_position = global_position


## Remplace la pièce d'une rubrique. `slot` = une clé de SLOTS, ou "Roues"
## pour changer les 6 roues d'un coup.
func set_part(slot: String, scene: PackedScene) -> void:
	if slot == "Roues":
		for socket in $Roues.get_children():
			_replace_in(socket, scene)
		return
	if not SLOTS.has(slot):
		push_error("Rubrique inconnue : %s" % slot)
		return
	_replace_in(get_node(SLOTS[slot]), scene)


## Retourne la pièce actuellement montée dans une rubrique (ou null).
func get_part(slot: String) -> Node3D:
	var socket: Node = $Roues.get_child(0) if slot == "Roues" else get_node(SLOTS[slot])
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


func _process(_delta: float) -> void:
	# Fait tourner les roues selon la distance parcourue vers l'avant.
	var moved := global_position - _last_position
	_last_position = global_position
	var forward := -global_basis.z.normalized()
	var radius := wheel_radius * global_basis.get_scale().x
	var angle := moved.dot(forward) / radius
	for socket in $Roues.get_children():
		# Les roues de gauche sont tournées de 180°, leur axe X est inversé.
		var side: float = signf(socket.transform.basis.x.x)
		for wheel in socket.get_children():
			wheel.rotate_x(-angle * side)
