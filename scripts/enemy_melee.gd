extends EnemyBase
## Ennemi Mêlée (docs/conception.md §5) : nombreux, rapides, fragiles.
## Machine à états :
##   CHERCHE_CIBLE → APPROCHE → ANNONCE → CHARGE → RECUPERE → CHERCHE_CIBLE
## - APPROCHE : se tourne vers la cible et court vers elle.
## - ANNONCE (télégraphe) : à `data.attack_range`, il s'arrête, gonfle et
##   clignote pendant `telegraph_time` ; il vise la cible pendant la première
##   partie (`telegraph_track_ratio`), puis sa direction est figée.
## - CHARGE : bond en ligne droite (direction figée) à `charge_speed` ; s'il
##   arrive au contact de la cible, il frappe une fois (`data.damage`).
## - RECUPERE : `recover_time` s sans marcher ni attaquer après la charge
##   (touchée ou ratée) ; il s'écarte seulement d'un joueur trop proche
##   (`recover_clear_distance`) pour ne pas rester collé au robot. C'est
##   le moment de le punir.
## Entre deux attaques, au moins `data.attack_cooldown` s (depuis le début de la
## charge) : en attendant, il recule jusqu'à `retreat_distance` m de sa cible (ou y
## revient s'il est plus loin), et les autres ennemis le traversent : il ne
## bloque plus ceux qui ont une attaque prête.

enum State { CHERCHE_CIBLE, APPROCHE, ANNONCE, CHARGE, RECUPERE }

@export var telegraph_time := 0.5   ## durée de l'annonce avant la charge (s)
## Immobilité après la charge, touchée ou ratée (s) : le moment de le punir.
@export var recover_time := 3.0
## Pendant cette immobilité, il s'écarte d'un joueur trop proche (posé contre
## ou sur le robot) jusqu'à cette distance à plat (m), sans se retourner…
@export var recover_clear_distance := 3.5
## …à cette vitesse (m/s).
@export var recover_clear_speed := 5.0
## Part de l'annonce pendant laquelle il suit encore la cible des yeux ; ensuite
## sa direction est figée : un pas de côté à ce moment fait rater la charge.
@export_range(0.0, 1.0) var telegraph_track_ratio := 0.5
@export var charge_speed := 20.0    ## vitesse de la charge (m/s)
@export var charge_time := 0.6      ## durée maximale de la charge (s)
## Distance entre les centres à laquelle la charge touche la cible (m).
@export var hit_reach := 1.8
## Angle maximal (degrés) entre l'avant et la cible pour lancer l'annonce.
@export var attack_angle_deg := 25.0
@export var telegraph_color := Color(1.0, 1.0, 0.85)  ## lueur de l'annonce
@export var telegraph_scale := 1.2  ## le corps gonfle de ça pendant l'annonce
## Contournement : bloqué contre un obstacle (rocher, bâtiment) pendant
## l'approche, il longe l'obstacle du côté de la cible jusqu'à ce que le
## chemin soit libre sur `detour_clear_distance` m, au plus `detour_time` s.
@export var detour_time := 3.0
@export var detour_clear_distance := 6.0
## Pendant l'approche, il réévalue sa cible toutes les `retarget_interval` s.
@export var retarget_interval := 0.5
## Contre un bâtiment, chacun vise un point du bord tiré au hasard à ±N° de
## son côté d'arrivée : ils se répartissent autour au lieu de faire la queue.
@export var approach_spread_deg := 70.0
## En attendant de pouvoir réattaquer, il recule jusqu'à cette distance de sa
## cible (m, mesurée au bord pour un bâtiment)…
@export var retreat_distance := 7.0
## …à cette fraction de sa vitesse de marche.
@export_range(0.1, 1.0) var retreat_speed_ratio := 0.5

var state := State.CHERCHE_CIBLE
var _state_time := 0.0
var _has_hit := false
var _cooldown_left := 0.0         # temps avant de pouvoir réattaquer (s)
var _retarget_left := 0.0         # temps avant de réévaluer la cible (s)
var _aim_owner: Node3D = null     # objectif pour lequel _aim_dir a été tiré
var _aim_dir := Vector3.ZERO      # côté du bâtiment visé (monde, depuis son centre)
var _ghost_with: Array[Node] = [] # ennemis qui le traversent (exceptions de collision)
var _ghost := false
var _visual: Node3D = null
var _materials: Array[StandardMaterial3D] = []
var _detour_dir := Vector3.ZERO   # direction du contournement (monde)
var _detour_left := 0.0           # temps de contournement restant (s)


func _ready() -> void:
	super()
	_visual = get_node_or_null("Visuel") as Node3D
	# Matériaux propres à cet ennemi (pour faire clignoter lui seul).
	if _visual:
		for m in _visual.find_children("*", "MeshInstance3D", true, false):
			var mi := m as MeshInstance3D
			var mat := mi.get_active_material(0) as StandardMaterial3D
			if mat:
				mat = mat.duplicate()
				if data and mi.name == "Corps":
					mat.albedo_color = data.color
				mi.material_override = mat
				_materials.append(mat)


func _physics_process(delta: float) -> void:
	_update_state(delta)
	super(delta)


func _set_state(s: State) -> void:
	state = s
	_state_time = 0.0
	_set_glow(0.0)
	if _visual:
		_visual.scale = Vector3.ONE
	if s == State.CHARGE:
		_has_hit = false
		_cooldown_left = data.attack_cooldown if data else 6.0
		var up := get_up()
		var fwd := -global_basis.z
		fwd = (fwd - up * fwd.dot(up)).normalized()
		velocity = fwd * charge_speed + up * velocity.dot(up)


func _update_state(delta: float) -> void:
	_state_time += delta
	_cooldown_left = maxf(_cooldown_left - delta, 0.0)
	# Sans attaque prête, il ne bloque pas les autres ennemis.
	_update_ghost(_cooldown_left > 0.0 and state != State.CHARGE)
	if target != null and not is_target_alive(target):
		target = null  # joueur mort ou objectif détruit : on en cherche un autre
	match state:
		State.CHERCHE_CIBLE:
			target = find_target()
			if target:
				_set_state(State.APPROCHE)
		State.APPROCHE:
			# Réévalue la cible de temps en temps : un joueur qui s'approche ou
			# qui tire attire l'ennemi (agro), sinon il va vers un objectif.
			_retarget_left -= delta
			if _retarget_left <= 0.0:
				_retarget_left = retarget_interval
				target = find_target()
			_update_detour(delta)
			if target == null:
				_set_state(State.CHERCHE_CIBLE)
			elif _cooldown_left <= 0.0 and _in_range() \
					and absf(angle_to_point(_aim_point())) <= deg_to_rad(attack_angle_deg):
				_set_state(State.ANNONCE)
		State.ANNONCE:
			var t := _state_time / maxf(telegraph_time, 0.01)
			_set_glow(0.5 + 0.5 * sin(t * TAU * 3.0))  # 3 clignotements
			if _visual:
				_visual.scale = Vector3.ONE * lerpf(1.0, telegraph_scale, minf(t * 2.0, 1.0))
			if _state_time >= telegraph_time:
				_set_state(State.CHARGE)
		State.CHARGE:
			if target and not _has_hit \
					and (distance_to_target() <= hit_reach or _bumped_into_target()):
				_has_hit = true
				var hurtbox := target.get_node_or_null("Hurtbox") as Hurtbox
				if hurtbox:
					hurtbox.hit(data.damage if data else 10.0, self)
			if _has_hit or _state_time >= charge_time:
				_set_state(State.RECUPERE)
		State.RECUPERE:
			if _state_time >= recover_time:
				_set_state(State.CHERCHE_CIBLE)


## Bloqué contre un mur (pas un autre perso) : on longe le mur du côté de la
## cible, jusqu'à ce que le chemin vers elle soit libre sur `detour_clear_distance` m
## (au plus `detour_time` s).
func _update_detour(delta: float) -> void:
	if _detour_left > 0.0:
		_detour_left = maxf(_detour_left - delta, 0.0)
		if target and detour_time - _detour_left > 0.2 and _path_clear():
			_detour_left = 0.0
	if target == null or not is_on_wall() or _cooldown_left > 0.0:
		return  # en recul ou en attente : pas de contournement
	if _bumped_into_target():
		return  # c'est le bâtiment visé : on l'attaque, on ne le contourne pas
	for k in get_slide_collision_count():
		var c := get_slide_collision(k)
		if c.get_collider() is CharacterBody3D:
			return  # un autre perso (le joueur, un ennemi) : pas un obstacle à contourner
	var up := get_up()
	var n := get_wall_normal()
	n = (n - up * n.dot(up)).normalized()
	var along := n.cross(up).normalized()
	# Côté de la cible ; une fois parti d'un côté, on le garde (sinon, face au
	# mur, il hésiterait entre les deux à chaque frame).
	var to := _aim_point() - global_position
	var side := along.dot(_detour_dir) if _detour_left > 0.0 else along.dot(to)
	if side < 0.0:
		along = -along
	_detour_dir = (along + n * 0.1).normalized()
	if _detour_left <= 0.0:
		_detour_left = detour_time


## Le chemin droit vers la cible est-il libre (pas de mur) sur les prochains
## detour_clear_distance m ? Rayon à hauteur du corps, sur la couche monde.
func _path_clear() -> bool:
	var up := get_up()
	var to := _aim_point() - global_position
	to = (to - up * to.dot(up)).normalized()
	var from := global_position + up * 0.5
	var query := PhysicsRayQueryParameters3D.create(from, from + to * detour_clear_distance, CollisionLayers.MONDE, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _attack_range() -> float:
	return data.attack_range if data else 8.0


func _in_range() -> bool:
	return target != null and distance_to_target() <= _attack_range()


## A-t-il heurté la cible ce frame (le bâtiment d'un objectif) ?
func _bumped_into_target() -> bool:
	if target == null or not target.has_method("owns_body"):
		return false
	for k in get_slide_collision_count():
		if target.owns_body(get_slide_collision(k).get_collider()):
			return true
	return false


func _get_move_input() -> Vector2:
	match state:
		State.APPROCHE:
			# Pas encore le droit de réattaquer : il recule (face à sa cible)
			# jusqu'à retreat_distance, puis attend à distance d'attaque.
			if _cooldown_left > 0.0 and target:
				var d := distance_to_target()
				if d < retreat_distance:
					return Vector2(0.0, -retreat_speed_ratio)
				if d <= _attack_range():
					return Vector2.ZERO
			return Vector2(0.0, 1.0)
		State.CHARGE:
			return Vector2(0.0, 1.0)
		State.RECUPERE:
			return _clear_input()
	return Vector2.ZERO


func _get_speed_multiplier() -> float:
	return charge_speed / maxf(move_speed, 0.01) if state == State.CHARGE else 1.0


func _get_turn_angle(delta: float) -> float:
	var tracking := state == State.APPROCHE or (state == State.ANNONCE \
			and _state_time < telegraph_time * telegraph_track_ratio)
	if state == State.APPROCHE and _detour_left > 0.0:
		return turn_toward(global_position + _detour_dir * 10.0, delta)
	if target and tracking:
		return turn_toward(_aim_point(), delta)
	return 0.0


## Lueur de l'annonce : 0 = éteinte, 1 = pleine.
func _set_glow(amount: float) -> void:
	for mat in _materials:
		mat.emission_enabled = amount > 0.0
		mat.emission = telegraph_color
		mat.emission_energy_multiplier = amount * 3.0


## Point visé : le centre d'un perso, ou un point du bord d'un bâtiment
## (objectif), propre à cet ennemi et tiré quand il choisit ce bâtiment.
func _aim_point() -> Vector3:
	if target == null:
		return global_position
	if not target.has_method("get_radius"):
		return target.global_position
	var up: Vector3 = target.global_basis.y
	if _aim_owner != target:
		_aim_owner = target
		var from := global_position - target.global_position
		from = (from - up * from.dot(up)).normalized()
		_aim_dir = from.rotated(up, deg_to_rad(randf_range(-approach_spread_deg, approach_spread_deg)))
	return target.global_position + _aim_dir * target.get_radius()


## Passage libre : tant que `on`, les autres ennemis le traversent et il les
## traverse (exceptions de collision dans les deux sens). Le joueur, les murs
## et les balles le touchent toujours. Les ennemis apparus entre-temps sont
## ajoutés à chaque frame.
func _update_ghost(on: bool) -> void:
	_ghost = on
	if on:
		for e in get_tree().get_nodes_in_group("enemies"):
			if e != self and e is PhysicsBody3D and not _ghost_with.has(e):
				add_collision_exception_with(e)
				e.add_collision_exception_with(self)
				_ghost_with.append(e)
		return
	if _ghost_with.is_empty():
		return
	for e in _ghost_with:
		if not is_instance_valid(e):
			continue
		# L'autre est peut-être lui-même en passage libre : on garde l'exception.
		if "_ghost" in e and e._ghost:
			continue
		remove_collision_exception_with(e)
		e.remove_collision_exception_with(self)
	_ghost_with.clear()


func is_ghost() -> bool:
	return _ghost


## Pendant la récupération : s'écarter du joueur le plus proche s'il est à
## moins de recover_clear_distance m (à plat), pour ne pas rester collé au
## robot ni lui boucher la vue. Renvoie l'entrée de déplacement (repère local).
func _clear_input() -> Vector2:
	var up := get_up()
	var away := Vector3.ZERO
	var best := recover_clear_distance
	for p in get_tree().get_nodes_in_group("players"):
		var to_me: Vector3 = global_position - (p as Node3D).global_position
		to_me -= up * to_me.dot(up)
		var d := to_me.length()
		if d < best:
			best = d
			away = to_me
	if best >= recover_clear_distance:
		return Vector2.ZERO
	var fwd := -global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	if away.length_squared() < 0.01:
		away = -fwd  # pile dessus : on recule
	away = away.normalized()
	var right := fwd.cross(up)
	return Vector2(away.dot(right) * recover_clear_speed / maxf(strafe_speed, 0.01),
			away.dot(fwd) * recover_clear_speed / maxf(move_speed, 0.01))
