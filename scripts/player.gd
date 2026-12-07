extends PlanetWalker
## Le joueur. Toute la logique "planète" vient de PlanetWalker.
##
## Actions (définies dans Projet → Paramètres du projet → Contrôles) :
##   forward / backward        → avancer / reculer
##   strafe_left / strafe_right → pas de côté
##   jump                      → sauter
##   sprint                    → courir (maintenir)
##   shoot_main                → tir principal : une balle jaune (maintenir = rafale)
##   shoot_secondary           → tir secondaire : 3 balles en éventail
## La souris (mouvement gauche/droite) fait tourner le personnage.

const BULLET_SCENE := preload("res://scenes/bullet.tscn")

@export var jump_speed := 10.0
@export var sprint_multiplier := 1.6     ## vitesse × ça pendant le sprint
@export var mouse_sensitivity := 0.003   ## radians par pixel de souris

@export_group("Tir")
@export var bullet_size_ratio := 0.15    ## taille de la balle / taille du joueur (0.15 = 15 %)
@export var bullet_speed := 30.0         ## m/s
@export var main_fire_delay := 0.15      ## secondes entre deux balles (tir principal)
@export var secondary_fire_delay := 0.6  ## secondes entre deux éventails (tir secondaire)
@export var spread_angle_deg := 12.0     ## écart entre les balles de l'éventail

var _mouse_turn := 0.0      # rotation accumulée par la souris depuis le dernier frame
var _main_cooldown := 0.0
var _secondary_cooldown := 0.0


func _ready() -> void:
	super()
	# On "capture" la souris : invisible et bloquée dans la fenêtre, pour tourner librement.
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse_turn -= event.relative.x * mouse_sensitivity


func _get_move_input() -> Vector2:
	var strafe := Input.get_axis("strafe_left", "strafe_right")
	var move := Input.get_axis("backward", "forward")
	return Vector2(strafe, move)


func _get_turn_angle(_delta: float) -> float:
	var angle := _mouse_turn
	_mouse_turn = 0.0
	return angle


func _get_speed_multiplier() -> float:
	return sprint_multiplier if Input.is_action_pressed("sprint") else 1.0


func _get_jump_speed() -> float:
	if Input.is_action_just_pressed("jump"):
		return jump_speed
	return 0.0


func _physics_process(delta: float) -> void:
	super(delta)  # d'abord le déplacement (code de PlanetWalker)

	_main_cooldown -= delta
	_secondary_cooldown -= delta

	if Input.is_action_pressed("shoot_main") and _main_cooldown <= 0.0:
		_main_cooldown = main_fire_delay
		_shoot(0.0, "ArmeGauche")  # tir principal = arme du bras gauche

	if Input.is_action_pressed("shoot_secondary") and _secondary_cooldown <= 0.0:
		_secondary_cooldown = secondary_fire_delay
		for i in [-1, 0, 1]:
			_shoot(deg_to_rad(spread_angle_deg) * i, "ArmeDroite")  # secondaire = bras droit


## Tire une balle depuis l'arme `weapon_slot` du robot ("ArmeGauche" ou
## "ArmeDroite"), tournée de `angle` (radians) vers la gauche.
func _shoot(angle: float, weapon_slot: String) -> void:
	var up := get_up()
	var forward := (-global_basis.z).rotated(up, angle)

	# Taille : 15 % de la hauteur du joueur (lue dans sa forme de collision).
	var player_height := 2.0
	var shape = $CollisionShape3D.shape
	if shape is CapsuleShape3D:
		player_height = shape.height
	var diameter := player_height * bullet_size_ratio

	var bullet := BULLET_SCENE.instantiate()
	bullet.planet = planet
	bullet.direction = forward
	bullet.speed = bullet_speed
	bullet.shooter = self
	bullet.scale = Vector3.ONE * diameter  # la scène bullet.tscn fait 1 m de diamètre
	# On ajoute la balle à la scène (pas au joueur, sinon elle suivrait ses mouvements).
	get_parent().add_child(bullet)
	# La balle part du bout du canon de l'arme choisie.
	var robot := get_node_or_null("Robot") as RobotBody
	if robot:
		bullet.global_position = robot.get_muzzle(weapon_slot).global_position
	else:
		bullet.global_position = global_position + forward * 0.8
