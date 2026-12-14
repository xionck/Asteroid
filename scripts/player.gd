extends PlanetWalker
## Le joueur. Toute la logique "planète" vient de PlanetWalker.
##
## Actions (définies dans Projet → Paramètres du projet → Contrôles) :
##   forward / backward        → avancer / reculer
##   strafe_left / strafe_right → pas de côté
##   jump                      → sauter
##   sprint                    → élan de sprint court (un appui = sprint_duration s)
##   shoot_main                → tir principal : une balle jaune (maintenir = rafale)
##   shoot_secondary           → tir secondaire : 3 balles en éventail
## Souris : libre au lancement ; un clic dans la fenêtre la capture (ce clic ne
## tire pas), Échap ou la perte du focus la rend.
## La souris gauche / droite fait tourner le personnage ; haut / bas fait
## regarder plus haut ou plus bas, ce qui règle aussi l'angle de tir (regard 0 =
## balles à hauteur constante, qui suivent la courbure de la lune). Le viseur
## s'affiche là où la trajectoire courbe de la balle touche quelque chose.

const BULLET_SCENE := preload("res://scenes/bullet.tscn")
const BULLET_SCRIPT := preload("res://scripts/bullet.gd")

@export var jump_speed := 10.0
@export var sprint_multiplier := 5.0     ## vitesse de marche × ça pendant le sprint
@export var sprint_duration := 0.3       ## durée d'un sprint par appui (s)
## Temps (s) pour revenir à la vitesse de marche à la fin du sprint, même en
## l'air : le sprint est un élan court, pas une longue glissade.
@export var sprint_end_brake_time := 0.25
## Part de la barre d'énergie consommée par un sprint (0.5 = la moitié).
## Sans assez d'énergie, l'appui ne fait rien.
@export_range(0.0, 1.0) var sprint_energy_cost := 0.5
## Temps (s) pour remplir la barre d'énergie depuis zéro.
@export var sprint_recharge_time := 20.0
## Gravité en plus quand on va plus vite que la marche (m/s², à pleine vitesse de
## sprint ; proportionnelle à l'excès de vitesse). Elle garde le robot près du
## sol : plus grand = décolle moins haut sur les rebords.
@export var sprint_extra_gravity := 20.0
## Part de la courbure de la lune compensée à grande vitesse (1 = toute). Au-delà
## d'environ 28 m/s, la gravité normale ne suffit plus à suivre la courbure :
## sans compensation, le robot s'envole comme s'il était en orbite.
@export_range(0.0, 1.5) var sprint_curvature_compensation := 1.0
@export var mouse_sensitivity := 0.003   ## radians par pixel de souris

@export_group("Tir")
@export var bullet_size_ratio := 0.15    ## taille de la balle / taille du joueur (0.15 = 15 %)
## Rayon de touche des balles contre les cibles (m) : plus large que la balle
## visible, pour toucher un ennemi qu'on a bien anticipé sans être parfait.
@export var bullet_hit_radius := 0.6
@export var bullet_speed := 30.0         ## m/s
@export var main_fire_delay := 0.15      ## secondes entre deux balles (tir principal)
@export var secondary_fire_delay := 0.6  ## secondes entre deux éventails (tir secondaire)
@export var spread_angle_deg := 12.0     ## écart entre les balles de l'éventail
@export var main_damage := 1.0           ## dégâts d'une balle du tir principal
@export var secondary_damage := 1.0      ## dégâts de chaque balle de l'éventail
## Ce que le viseur peut viser (le long de la trajectoire des balles).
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
## Angle de tir le plus bas et le plus haut des armes (degrés ; 0 = à hauteur
## constante au-dessus de la lune).
@export_range(-80.0, 0.0) var aim_min_deg := -45.0
@export_range(0.0, 80.0) var aim_max_deg := 60.0
## Angle de tir = regard × ce gain (1 = regarder 10° plus haut tire 10° plus haut).
@export var aim_look_gain := 1.0
## Longueur d'un segment du tracé de la trajectoire pour le viseur (m) : plus
## petit = plus précis, plus coûteux.
@export var aim_trace_step := 1.0
## En dessous de cette distance (m) au point visé, les balles partent droit
## devant au lieu de converger (évite de tirer en travers quand on vise à ses pieds).
@export var aim_converge_min_distance := 3.0
## Point autour duquel la caméra tourne quand on regarde haut / bas (local au joueur).
@export var aim_camera_pivot := Vector3(0, 0.5, 0)

@export_group("Caméra élastique")
## La caméra est reliée au joueur par un "élastique" : raideur (plus grand =
## suit de plus près) en marche normale et pendant le sprint.
@export var camera_stiffness := 30.0
@export var camera_sprint_stiffness := 2.0
## Amortissement de l'élastique (1 = aucun rebond, plus petit = rebondit).
@export_range(0.1, 1.5) var camera_damping := 1.0
## Durée du retour de la caméra derrière le robot après un sprint (s) : la
## raideur remonte en douceur (courbe en S), sans à-coup ni rebond.
@export var camera_return_time := 0.5
## Retard maximal de la caméra (m) : au-delà, l'élastique ne s'étire plus.
@export var camera_max_lag := 8.0

var _mouse_turn := 0.0      # rotation accumulée par la souris depuis le dernier frame
var _capture_click := false # le clic qui vient de capturer la souris (il ne tire pas)
var _main_cooldown := 0.0
var _secondary_cooldown := 0.0
var _look_pitch := 0.0      # regard haut / bas de la caméra (radians, + = vers le haut)
var _aim_pitch := 0.0       # angle de tir des armes vers le point visé (radians)
var _aim_point := Vector3.ZERO  # point visé (monde) : là où pointe le viseur
var _aim_on_target := false      # le viseur est sur un ennemi ou une structure ennemie
var _camera_rest := Transform3D.IDENTITY  # position de départ de la caméra
var _cam_pos := Vector3.ZERO      # position de la caméra (monde), au bout de l'élastique
var _cam_vel := Vector3.ZERO
var _cam_target_prev := Vector3.ZERO  # place de repos au frame précédent (pour sa vitesse)
var _cam_stiffness := 0.0         # raideur actuelle (passe en douceur d'une valeur à l'autre)
var _cam_started := false
var _cam_return_t := -1.0        # temps depuis la fin du sprint (s), -1 = pas de retour en cours
var _bullet_lifetime := 2.0       # durée de vie d'une balle (lue dans bullet.tscn) : portée
var _sprint_left := 0.0           # temps de sprint restant (s)
var _sprint_braking := false      # freinage net de fin de sprint en cours
var energy := 1.0                 # barre d'énergie du sprint (0 à 1)


func _ready() -> void:
	super()
	# La souris n'est PAS capturée au lancement (on garde la main sur l'éditeur) :
	# un clic dans la fenêtre du jeu la capture, Échap la rend (_unhandled_input).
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
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	# Clic dans la fenêtre : on capture la souris (invisible et bloquée, pour
	# tourner librement). Ce clic-là ne tire pas.
	if event is InputEventMouseButton and event.pressed and not captured and not _game_over():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_capture_click = true
		_set_mouse_hint(false)
		get_viewport().set_input_as_handled()
		return
	# Échap : on rend la souris (pour revenir à l'éditeur ou à une autre fenêtre).
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_ESCAPE and captured:
		_release_mouse()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion and captured:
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


## Gravité renforcée à grande vitesse (sprint et freinage qui suit) : on
## compense la courbure de la lune (vitesse² / rayon, au-delà de la marche) et on
## ajoute `sprint_extra_gravity`, proportionnelle à l'excès de vitesse. À la
## vitesse de marche, rien ne change.
func _get_gravity() -> float:
	var up := get_up()
	var speed := (velocity - up * velocity.dot(up)).length()
	if speed <= move_speed:
		return gravity_strength
	var r := global_position.distance_to(planet.global_position)
	var curvature := (speed * speed - move_speed * move_speed) / r * sprint_curvature_compensation
	var excess := clampf((speed - move_speed) / (move_speed * maxf(sprint_multiplier - 1.0, 0.01)), 0.0, 1.0)
	return gravity_strength + curvature + sprint_extra_gravity * excess


func _get_speed_multiplier() -> float:
	return sprint_multiplier if _sprint_left > 0.0 else 1.0


## Le sprint est un élan court : un appui donne `sprint_duration` secondes de
## sprint, même si on garde la touche enfoncée. Il faut relâcher puis
## réappuyer pour en relancer un. Seul l'appui compte : relâcher ou garder la
## touche enfoncée ne change rien, le sprint dure toujours sprint_duration.
## L'élan est immédiat : au début du sprint, la vitesse saute à la vitesse de
## sprint dans la direction demandée (pas d'accélération progressive). À la
## fin, un freinage net ramène à la vitesse de marche en `sprint_end_brake_time`,
## même en l'air (sinon le robot, décollé par le relief, glisse plus de 3 s).
## Chaque sprint coûte `sprint_energy_cost` de la barre d'énergie, qui se
## recharge en continu ; sans assez d'énergie ou sans direction, l'appui ne fait rien.
func _update_sprint(delta: float) -> void:
	var bar := get_node_or_null("HUD/Energie")
	energy = minf(energy + delta / maxf(sprint_recharge_time, 0.01), 1.0)
	if Input.is_action_just_pressed("sprint") and _get_move_input() != Vector2.ZERO:
		if energy >= sprint_energy_cost - 0.0001:
			energy -= sprint_energy_cost
			_sprint_left = sprint_duration
			_sprint_braking = false
			_sprint_burst()
		else:
			if bar:
				bar.refuse()  # pas assez d'énergie : la barre clignote
	elif _sprint_left > 0.0:
		_sprint_left = maxf(_sprint_left - delta, 0.0)
		_sprint_braking = _sprint_left == 0.0
	if _sprint_braking:
		_brake_after_sprint(delta)
	if bar:
		bar.show_energy(energy, sprint_energy_cost)


## Freinage net de fin de sprint : la vitesse au sol redescend vers la vitesse
## de marche au rythme (vitesse de sprint - marche) / sprint_end_brake_time,
## en gardant sa direction. S'arrête une fois revenu à la marche.
func _brake_after_sprint(delta: float) -> void:
	var up := get_up()
	var vertical := up * velocity.dot(up)
	var horizontal := velocity - vertical
	var speed := horizontal.length()
	if speed <= move_speed:
		_sprint_braking = false
		return
	var rate := move_speed * maxf(sprint_multiplier - 1.0, 0.0) / maxf(sprint_end_brake_time, 0.01)
	var new_speed := maxf(speed - rate * delta, move_speed)
	velocity = vertical + horizontal * (new_speed / speed)
	if new_speed <= move_speed:
		_sprint_braking = false


## Met tout de suite la vitesse au sol à la vitesse de sprint, dans la direction
## des touches de déplacement (rien si aucune n'est enfoncée). Ne ralentit
## jamais : si on va déjà plus vite dans un sens, on garde cette vitesse.
func _sprint_burst() -> void:
	var input := _get_move_input()
	if input == Vector2.ZERO or planet == null:
		return
	var up := get_up()
	var forward := -global_basis.z
	forward = (forward - up * forward.dot(up)).normalized()
	var right := forward.cross(up)
	var fwd := velocity.dot(forward)
	var side := velocity.dot(right)
	var want_fwd := input.y * move_speed * sprint_multiplier
	var want_side := input.x * strafe_speed * sprint_multiplier
	if absf(want_fwd) > absf(fwd) or signf(want_fwd) != signf(fwd):
		fwd = want_fwd if input.y != 0.0 else fwd
	if absf(want_side) > absf(side) or signf(want_side) != signf(side):
		side = want_side if input.x != 0.0 else side
	velocity = forward * fwd + right * side + up * velocity.dot(up)


func _get_jump_speed() -> float:
	if Input.is_action_just_pressed("jump"):
		return jump_speed
	return 0.0


func _physics_process(delta: float) -> void:
	_update_sprint(delta)
	super(delta)  # d'abord le déplacement (code de PlanetWalker)
	_update_camera(delta)
	_update_aim()

	_main_cooldown -= delta
	_secondary_cooldown -= delta

	# Le clic qui a capturé la souris ne tire pas, jusqu'à ce qu'on le relâche.
	if _capture_click and not Input.is_action_pressed("shoot_main") \
			and not Input.is_action_pressed("shoot_secondary"):
		_capture_click = false
	if _capture_click:
		return

	if Input.is_action_pressed("shoot_main") and _main_cooldown <= 0.0:
		_main_cooldown = main_fire_delay
		_shoot(0.0, "ArmeGauche", main_damage)  # tir principal = arme du bras gauche

	if Input.is_action_pressed("shoot_secondary") and _secondary_cooldown <= 0.0:
		_secondary_cooldown = secondary_fire_delay
		for i in [-1, 0, 1]:
			_shoot(deg_to_rad(spread_angle_deg) * i, "ArmeDroite", secondary_damage)  # secondaire = bras droit


## Rend la souris (visible et libre).
func _release_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_set_mouse_hint(true)


## La fenêtre du jeu perd le focus (clic dans l'éditeur, Alt+Tab) : on rend la souris.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_release_mouse()


func _game_over() -> bool:
	var game := get_tree().get_first_node_in_group("game_state")
	return game != null and game.is_over()


## Message « Clic pour jouer » tant que la souris n'est pas capturée.
func _set_mouse_hint(on: bool) -> void:
	var hint := get_node_or_null("HUD/Souris") as CanvasItem
	if hint:
		hint.visible = on and not _game_over()


## Mort du joueur : la partie est finie (décision §2 du document de conception).
## Pour l'instant le robot s'arrête ; l'écran de fin viendra avec GameState.
func _on_died(_source: Node) -> void:
	set_physics_process(false)
	velocity = Vector3.ZERO


## Tire une balle depuis l'arme `weapon_slot` du robot ("ArmeGauche" ou
## "ArmeDroite"), vers le point visé avec l'angle de tir actuel, tournée de
## `angle` (radians) vers la gauche.
func _shoot(angle: float, weapon_slot: String, damage: float) -> void:
	var start := _muzzle_position(weapon_slot)
	var up := (start - planet.global_position).normalized()
	var forward := _converge_direction(start).rotated(up, angle)

	# Taille : 15 % de la hauteur du joueur (lue dans sa forme de collision).
	var player_height := 2.0
	var shape = $CollisionShape3D.shape
	if shape is CapsuleShape3D:
		player_height = shape.height
	var diameter := player_height * bullet_size_ratio

	var bullet := BULLET_SCENE.instantiate()
	bullet.planet = planet
	bullet.direction = forward
	# Une part de la vitesse fait monter (ou descendre) la balle.
	bullet.speed = bullet_speed * cos(_aim_pitch)
	bullet.climb_speed = bullet_speed * sin(_aim_pitch)
	bullet.shooter = self
	bullet.damage = damage
	bullet.scale = Vector3.ONE * diameter  # la scène bullet.tscn fait 1 m de diamètre
	bullet.hit_radius = bullet_hit_radius
	# On ajoute la balle à la scène (pas au joueur, sinon elle suivrait ses mouvements).
	get_parent().add_child(bullet)
	bullet.global_position = start  # part du bout du canon


func _muzzle_position(weapon_slot: String) -> Vector3:
	var robot := get_node_or_null("Robot") as RobotBody
	if robot:
		return robot.get_muzzle(weapon_slot).global_position
	return global_position - global_basis.z * 0.8


## Direction de départ d'une balle tirée depuis `start` (un canon, sur le côté
## du robot) : vers le point visé, à plat sur la lune. Les balles des deux bras
## convergent ainsi sur le viseur au lieu de filer parallèlement à ~1 m du
## centre (elles frôlaient un ennemi pile devant). Sur une sphère, la direction
## de l'écart projetée sur le plan tangent suit le grand cercle vers la cible.
func _converge_direction(start: Vector3) -> Vector3:
	var up := (start - planet.global_position).normalized()
	var to := _aim_point - start
	to -= up * to.dot(up)
	if to.length() < aim_converge_min_distance:
		return _shot_direction(start)
	return to.normalized()


## Point de départ du tracé du viseur : le canon `weapon_slot` ramené dans
## l'axe du robot (même hauteur, plus d'écart sur le côté).
func _aim_origin(weapon_slot: String) -> Vector3:
	var muzzle := _muzzle_position(weapon_slot)
	var up := (muzzle - planet.global_position).normalized()
	var side := up.cross(_shot_direction(muzzle)).normalized()
	return muzzle - side * (muzzle - global_position).dot(side)


## Avant du joueur à plat sur la lune (tangente à la surface en `start`).
func _shot_direction(start: Vector3) -> Vector3:
	var up := (start - planet.global_position).normalized()
	var fwd := -global_basis.z
	return (fwd - up * fwd.dot(up)).normalized()


## Suit la trajectoire courbe d'une balle (même calcul que bullet.gd) partie de
## `start`, par segments de `aim_trace_step` m, jusqu'à la portée des balles.
## Retourne le premier contact ({position, collider…}) ou {} si rien n'est touché ;
## dans ce cas `end` reçoit le dernier point de la trajectoire.
func _trace_shot(start: Vector3, pitch: float, end: Array) -> Dictionary:
	var center := planet.global_position
	var offset := start - center
	var direction := _shot_direction(start)
	var speed := bullet_speed * cos(pitch)
	var climb := bullet_speed * sin(pitch)
	var dt := aim_trace_step / bullet_speed
	var steps := ceili(_bullet_lifetime / dt)
	var space := get_world_3d().direct_space_state
	for i in steps:
		var next := BULLET_SCRIPT.step(offset, direction, speed, climb, dt)
		var q := PhysicsRayQueryParameters3D.create(center + offset, center + next[0], aim_mask, [get_rid()])
		var hit := space.intersect_ray(q)
		if hit:
			return hit
		offset = next[0]
		direction = next[1]
	end.append(center + offset)
	return {}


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
		_cam_target_prev = target.origin
	# Vitesse de la place de repos (elle suit le joueur).
	var target_vel := (target.origin - _cam_target_prev) / delta if delta > 0.0 else Vector3.ZERO
	_cam_target_prev = target.origin
	# Souple seulement pendant le sprint (sprint_duration) : dès qu'il se termine, la
	# caméra revient, quel que soit son retard (même pendant le freinage qui suit).
	if _sprint_left > 0.0:
		_cam_stiffness = camera_sprint_stiffness  # la caméra se détache tout de suite
		_cam_return_t = 0.0
	elif _cam_return_t >= 0.0:
		# Retour : la raideur passe de celle du sprint à la normale en
		# camera_return_time s, en courbe en S (départ et arrivée en douceur), et
		# en échelle log (chaque palier de raideur dure autant).
		_cam_return_t += delta
		var s := smoothstep(0.0, maxf(camera_return_time, 0.01), _cam_return_t)
		_cam_stiffness = camera_sprint_stiffness * pow(camera_stiffness / maxf(camera_sprint_stiffness, 0.01), s)
		if s >= 1.0:
			_cam_return_t = -1.0
	else:
		_cam_stiffness = camera_stiffness
	# Ressort : accélération = w² × écart - 2 × amortissement × w × vitesse relative.
	# L'amortissement agit sur la vitesse PAR RAPPORT au joueur : à vitesse
	# constante la caméra ne traîne pas, et le retour prend le même temps que le
	# joueur roule vite ou non.
	var w := _cam_stiffness
	var accel := (target.origin - _cam_pos) * w * w - (_cam_vel - target_vel) * 2.0 * camera_damping * w
	_cam_vel += accel * delta
	_cam_pos += _cam_vel * delta
	# L'élastique ne s'étire pas au-delà de camera_max_lag.
	var lag := _cam_pos - target.origin
	if lag.length() > camera_max_lag:
		_cam_pos = target.origin + lag.normalized() * camera_max_lag
	cam.global_transform = Transform3D(target.basis, _cam_pos)


## Visée : le regard haut / bas donne l'angle de tir (0 = balles à hauteur
## constante). On suit la trajectoire courbe de la balle du tir principal : le
## premier objet touché (sol, rocher, ennemi...) devient le point visé, sinon
## c'est le bout de la trajectoire. Le viseur s'affiche sur ce point à l'écran
## (il bouge donc un peu) et devient rouge sur un ennemi.
func _update_aim() -> void:
	var cam := get_node_or_null("Camera3D") as Camera3D
	if cam == null or planet == null:
		return
	_aim_pitch = clampf(_look_pitch * aim_look_gain, deg_to_rad(aim_min_deg), deg_to_rad(aim_max_deg))
	var end := []
	var hit := _trace_shot(_aim_origin("ArmeGauche"), _aim_pitch, end)
	_aim_on_target = false
	if hit:
		_aim_point = hit.position
		_aim_on_target = hit.collider.is_in_group("enemies") or hit.collider.is_in_group("enemy_structures")
	else:
		_aim_point = end[0]

	var robot := get_node_or_null("Robot") as RobotBody
	if robot:
		# Les bras sont dans le repère du robot, qui peut pencher (pente) : on
		# retire l'inclinaison du robot vers l'avant pour viser juste.
		var body_pitch := asin(clampf((-robot.global_basis.z.normalized()).dot(get_up()), -1.0, 1.0))
		robot.set_aim_pitch(_aim_pitch - body_pitch)

	var viseur := get_node_or_null("HUD/Viseur")
	if viseur:
		var size := get_viewport().get_visible_rect().size
		var screen := size * 0.5
		if not cam.is_position_behind(_aim_point):
			screen = cam.unproject_position(_aim_point).clamp(Vector2.ZERO, size)
		viseur.show_at(screen, _aim_on_target)
