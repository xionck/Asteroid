extends Node
## Séquence de démonstration scriptée, pour enregistrer une vidéo avec le
## Movie Maker de Godot (aucune touche à presser) :
##
##   Godot_console.exe --path . --resolution 1280x720 --fixed-fps 30 \
##     --write-movie capture.avi --quit-after 300 res://tools/capture/capture_demo.tscn
##
## Le robot roule (sprint) vers le cratère le plus proche, saute au rebord,
## tire en l'air puis à l'atterrissage. Ce nœud est placé AVANT la scène Main
## dans l'arbre : il « appuie sur les touches » avant que le joueur les lise.

const CRATERS_FILE := "res://assets/planet/lune_craters.json"

@export var start_delay := 0.4      ## secondes avant de démarrer (s)
@export var shoot_from := 1.0       ## début de la rafale principale (s)
@export var jump_before_rim := 0.6  ## on saute à cette distance du rebord (m)
@export var steer_speed := 2.0      ## vitesse max de braquage vers le cratère (rad/s)

var _t := 0.0
var _player: Node3D
var _planet: Node3D
var _target_dir := Vector3.ZERO  # direction du centre du cratère visé (depuis le centre de la lune)
var _rim_angle := 0.0            # rayon angulaire du cratère (radians)
var _radius := 80.0
var _jump_time := -1.0
var _landed_time := -1.0


func _ready() -> void:
	var main := $Main
	# Pas de panneau d'équipement dans la démo : on lance la partie tout de suite.
	var panel := main.get_node_or_null("HUDEquipement/Equipement")
	if panel:
		panel.choose("SprintOffensif")
	_player = main.get_node("Player")
	_planet = main.get_node("Planet")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CRATERS_FILE))
	_radius = data["planet_radius"]
	# Le cratère dont le rebord est le plus proche du point de départ.
	var up := (_player.global_position - _planet.global_position).normalized()
	var best := INF
	for c in data["craters"]:
		var d := Vector3(c["dir"][0], c["dir"][1], c["dir"][2]).normalized()
		var rim: float = c["radius"] / _radius
		var dist := up.angle_to(d) - rim
		if c["radius"] >= 10.0 and dist > 0.15 and dist < best:
			best = dist
			_target_dir = d
			_rim_angle = rim
	print("capture : rebord visé à %.1f m" % (best * _radius))


func _physics_process(delta: float) -> void:
	_t += delta
	if _t < start_delay or _target_dir == Vector3.ZERO:
		return
	var up := (_player.global_position - _planet.global_position).normalized()
	var to_rim := (up.angle_to(_target_dir) - _rim_angle) * _radius  # m

	# Rouler vers le centre du cratère.
	_press("forward", true)
	_press("sprint", _jump_time < 0.0 or _t - _jump_time < 1.5)
	var fwd: Vector3 = -_player.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var want := (_target_dir - up * _target_dir.dot(up)).normalized()
	var err := atan2(up.dot(fwd.cross(want)), fwd.dot(want))
	if _landed_time > 0.0:
		err = 0.6  # après l'atterrissage : on tourne un peu pour montrer la scène
	_player.set("_mouse_turn", clampf(err, -steer_speed * delta, steer_speed * delta))

	# Saut au rebord.
	if _jump_time < 0.0 and (to_rim <= jump_before_rim or _t > 7.0):
		_jump_time = _t
		Input.action_press("jump")
	elif Input.is_action_pressed("jump"):
		Input.action_release("jump")
	var on_floor: bool = _player.is_on_floor()
	if _jump_time > 0.0 and _landed_time < 0.0 and on_floor and _t - _jump_time > 0.3:
		_landed_time = _t

	# Tirs : rafale principale, éventails secondaires en l'air et après l'atterrissage.
	_press("shoot_main", _t >= shoot_from)
	_press("shoot_secondary", _jump_time > 0.0 and fmod(_t - _jump_time, 1.2) < 0.1)


func _press(action: String, pressed: bool) -> void:
	if pressed and not Input.is_action_pressed(action):
		Input.action_press(action)
	elif not pressed and Input.is_action_pressed(action):
		Input.action_release(action)
