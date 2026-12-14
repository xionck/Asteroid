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
## La souris gauche / droite fait tourner le personnage ; haut / bas fait
## regarder plus haut ou plus bas. On tire là où pointe le viseur (centre de
## l'écran) : les balles partent des armes et montent / descendent pour y aller.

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
@export var main_damage := 1.0           ## dégâts d'une balle du tir principal
@export var secondary_damage := 1.0      ## dégâts de chaque balle de l'éventail
## Ce que le viseur peut viser (rayon depuis la caméra).
@export_flags_3d_physics var aim_mask := CollisionLayers.MONDE | CollisionLayers.ENNEMIS | CollisionLayers.STRUCTURES_ENNEMIES

@export_group("Visée")
## Sensibilité verticale de la souris (radians par pixel).
@export var aim_sensitivity := 0.003
## Inverse l'axe vertical (souris vers le haut = regarder vers le bas).
@export var aim_invert := false
## Regard le plus bas et le plus haut de la caméra (degrés ; 0 = position de départ).
## Vers le haut, la caméra passe derrière et sous le robot : au-delà de ~20°
## elle toucherait le sol.
@export_range(-60.0, 0.0) var look_min_deg := -20.0
@export_range(0.0, 60.0) var look_max_deg := 20.0
## Angle de tir le plus bas et le plus haut des armes (degrés ; 0 = horizontal).
@export_range(-80.0, 0.0) var aim_min_deg := -45.0
@export_range(0.0, 80.0) var aim_max_deg := 60.0
## Point autour duquel la caméra tourne quand on regarde haut / bas (local au joueur).
@export var aim_camera_pivot := Vector3(0, 0.5, 0)
## Position du viseur à l'écran (0,0 = coin haut gauche, 1,1 = coin bas droit).
@export var crosshair_screen := Vector2(0.5, 0.5)

@export_group("Caméra élastique")
## La caméra est reliée au joueur par un "élastique" : raideur (plus grand =
## suit de plus près) en marche normale et pendant le sprint.
@export var camera_stiffness := 30.0
@export var camera_sprint_stiffness := 4.5
## Amortissement de l'élastique (1 = aucun rebond, plus petit = rebondit).
@export_range(0.1, 1.5) var camera_damping := 0.55
## Vitesse de passage d'une raideur à l'autre (début / fin du sprint).
@export var camera_blend_speed := 1.5
## Retard maximal de la caméra (m) : au-delà, l'élastique ne s'étire plus.
@export var camera_max_lag := 7.0

var _mouse_turn := 0.0      # rotation accumulée par la souris depuis le dernier frame
var _main_cooldown := 0.0
var _secondary_cooldown := 0.0
var _look_pitch := 0.0      # regard haut / bas de la caméra (radians, + = vers le haut)
var _aim_pitch := 0.0       # angle de tir des armes vers le point visé (radians)
var _aim_point := Vector3.ZERO  # point visé (monde) : là où pointe le viseur
var _camera_rest := Transform3D.IDENTITY  # position de départ de la caméra
var _cam_pos := Vector3.ZERO      # position de la caméra (monde), au bout de l'élastique
var _cam_vel := Vector3.ZERO
var _cam_stiffness := 0.0         # raideur actuelle (passe en douceur d'une valeur à l'autre)
var _cam_started := false
var _bullet_lifetime := 2.0       # durée de vie d'une balle (lue dans bullet.tscn) : portée


func _ready() -> void:
	super()
	# On "capture" la souris : invisible et bloquée dans la fenêtre, pour tourner librement.
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_cam_stiffness = camera_stiffness
	var health := get_node_or_null("Health") as Health
	if health:
		health.died.connect(_on_died)
	var probe := BULLET_SCENE.instantiate()
	_bullet_lifetime = probe.lifetime
	probe.free()
	if has_node("Camera3D"):
		_camera_rest = $Camera3D.transform
		# La caméra ne suit plus le joueur automatiquement : on la place nous-mêmes
		# (élastique), en coordonnées monde.
		$Camera3D.top_level = true


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse_turn -= event.relative.x * mouse_sensitivity
		# Souris haut / bas : la caméra regarde plus haut / plus bas.
		var dy: float = event.relative.y * aim_sensitivity
		_look_pitch += dy if aim_invert else -dy
		_look_pitch = clampf(_look_pitch, deg_to_rad(look_min_deg), deg_to_rad(look_max_deg))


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
	_update_camera(delta)
	_update_aim()

	_main_cooldown -= delta
	_secondary_cooldown -= delta

	if Input.is_action_pressed("shoot_main") and _main_cooldown <= 0.0:
		_main_cooldown = main_fire_delay
		_shoot(0.0, "ArmeGauche", main_damage)  # tir principal = arme du bras gauche

	if Input.is_action_pressed("shoot_secondary") and _secondary_cooldown <= 0.0:
		_secondary_cooldown = secondary_fire_delay
		for i in [-1, 0, 1]:
			_shoot(deg_to_rad(spread_angle_deg) * i, "ArmeDroite", secondary_damage)  # secondaire = bras droit


## Mort du joueur : la partie est finie (décision §2 du document de conception).
## Pour l'instant le robot s'arrête ; l'écran de fin viendra avec GameState.
func _on_died(_source: Node) -> void:
	set_physics_process(false)
	velocity = Vector3.ZERO


## Tire une balle depuis l'arme `weapon_slot` du robot ("ArmeGauche" ou
## "ArmeDroite") vers le point visé, tournée de `angle` (radians) vers la gauche.
func _shoot(angle: float, weapon_slot: String, damage: float) -> void:
	var start := _muzzle_position(weapon_slot)
	var shot := _shot_towards(start, _aim_point)
	var forward: Vector3 = shot[0]
	var pitch: float = shot[1]
	forward = forward.rotated((start - planet.global_position).normalized(), angle)

	# Taille : 15 % de la hauteur du joueur (lue dans sa forme de collision).
	var player_height := 2.0
	var shape = $CollisionShape3D.shape
	if shape is CapsuleShape3D:
		player_height = shape.height
	var diameter := player_height * bullet_size_ratio

	var bullet := BULLET_SCENE.instantiate()
	bullet.planet = planet
	bullet.direction = forward
	# Une part de la vitesse fait monter (ou descendre) la balle vers le point visé.
	bullet.speed = bullet_speed * cos(pitch)
	bullet.climb_speed = bullet_speed * sin(pitch)
	bullet.shooter = self
	bullet.damage = damage
	bullet.scale = Vector3.ONE * diameter  # la scène bullet.tscn fait 1 m de diamètre
	# On ajoute la balle à la scène (pas au joueur, sinon elle suivrait ses mouvements).
	get_parent().add_child(bullet)
	bullet.global_position = start  # part du bout du canon


func _muzzle_position(weapon_slot: String) -> Vector3:
	var robot := get_node_or_null("Robot") as RobotBody
	if robot:
		return robot.get_muzzle(weapon_slot).global_position
	return global_position - global_basis.z * 0.8


## Direction de départ (tangente à la planète) et angle de montée pour qu'une
## balle partie de `start` passe par `target`. Les balles (bullet.gd) font le
## tour de la planète en montant / descendant à vitesse constante : il faut
## monter de (rayon visé - rayon de départ) pendant la distance au sol.
## Retourne [direction, angle].
func _shot_towards(start: Vector3, target: Vector3) -> Array:
	var center := planet.global_position
	var s_off := start - center
	var t_off := target - center
	var r := s_off.length()
	var up := s_off / r
	var dir := t_off - up * t_off.dot(up)
	if dir.length_squared() < 0.0001:
		dir = -global_basis.z - up * (-global_basis.z).dot(up)
	dir = dir.normalized()
	# Une balle qui monte tourne de moins en moins vite autour de la planète (son
	# rayon grandit). Calcul exact : tan(angle) = ln(rayon visé / rayon de départ)
	# / angle à parcourir autour du centre.
	var arc := s_off.angle_to(t_off)
	var pitch := atan2(log(maxf(t_off.length(), 0.01) / r), maxf(arc, 0.0001))
	pitch = clampf(pitch, deg_to_rad(aim_min_deg), deg_to_rad(aim_max_deg))
	return [dir, pitch]


## Caméra au bout d'un élastique (ressort amorti) : elle vise la place qu'elle
## aurait si elle était fixée au joueur (en tournant autour de lui selon le
## regard haut / bas). Très raide en marche (elle colle), souple pendant le
## sprint (elle prend du retard, puis revient en douceur).
func _update_camera(delta: float) -> void:
	var cam := get_node_or_null("Camera3D") as Camera3D
	if cam == null:
		return
	var rot := Transform3D(Basis(Vector3.RIGHT, _look_pitch), Vector3.ZERO)
	var pivot := Transform3D(Basis.IDENTITY, aim_camera_pivot)
	var target := global_transform * pivot * rot * pivot.affine_inverse() * _camera_rest
	if not _cam_started or _cam_pos.distance_to(target.origin) > 50.0:
		# Premier frame, ou téléportation : on place la caméra directement.
		_cam_started = true
		_cam_pos = target.origin
		_cam_vel = Vector3.ZERO
	var horizontal := velocity - get_up() * velocity.dot(get_up())
	var sprinting := _get_speed_multiplier() > 1.0 and horizontal.length() > move_speed * 1.05
	var wanted := camera_sprint_stiffness if sprinting else camera_stiffness
	_cam_stiffness = lerpf(_cam_stiffness, wanted, 1.0 - exp(-camera_blend_speed * delta))
	# Ressort : accélération = w² × écart - 2 × amortissement × w × vitesse
	var w := _cam_stiffness
	var accel := (target.origin - _cam_pos) * w * w - _cam_vel * 2.0 * camera_damping * w
	_cam_vel += accel * delta
	_cam_pos += _cam_vel * delta
	# L'élastique ne s'étire pas au-delà de camera_max_lag.
	var lag := _cam_pos - target.origin
	if lag.length() > camera_max_lag:
		_cam_pos = target.origin + lag.normalized() * camera_max_lag
	cam.global_transform = Transform3D(target.basis, _cam_pos)


## Visée depuis la caméra : un rayon part de la caméra et passe par le viseur.
## Le premier objet touché (sol, rocher, ennemi...) devient le point visé ;
## sinon c'est le point du rayon à la portée des balles. Les bras se lèvent ou
## se baissent vers ce point, et le viseur devient rouge sur un ennemi.
func _update_aim() -> void:
	var cam := get_node_or_null("Camera3D") as Camera3D
	if cam == null or planet == null:
		return
	var screen := get_viewport().get_visible_rect().size * crosshair_screen
	var from := cam.project_ray_origin(screen)
	var ray_dir := cam.project_ray_normal(screen)
	var reach := bullet_speed * _bullet_lifetime
	var q := PhysicsRayQueryParameters3D.create(from, from + ray_dir * reach, aim_mask, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var on_target := false
	if hit:
		_aim_point = hit.position
		on_target = hit.collider is PlanetWalker
	else:
		_aim_point = from + ray_dir * reach

	var shot := _shot_towards(_muzzle_position("ArmeGauche"), _aim_point)
	_aim_pitch = shot[1]
	var robot := get_node_or_null("Robot") as RobotBody
	if robot:
		# Les bras sont dans le repère du robot, qui peut pencher (pente) : on
		# retire l'inclinaison du robot vers l'avant pour viser juste.
		var body_pitch := asin(clampf((-robot.global_basis.z.normalized()).dot(get_up()), -1.0, 1.0))
		robot.set_aim_pitch(_aim_pitch - body_pitch)

	var viseur := get_node_or_null("HUD/Viseur")
	if viseur:
		viseur.show_at(screen, on_target)
