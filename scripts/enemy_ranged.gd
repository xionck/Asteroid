class_name EnemyRanged
extends EnemyBase
## Base des ennemis qui attaquent à distance (docs/conception.md §5) : Tireur,
## Spray, AOE. Ils ne foncent pas au contact : ils se placent à portée de leur
## cible et l'attaquent de là.
## Machine à états :
##   CHERCHE_CIBLE → APPROCHE → ANNONCE → ATTAQUE → RECUPERE → CHERCHE_CIBLE
## - APPROCHE : marche vers la cible jusqu'à `data.attack_range`, recule si elle
##   est à moins de `min_range`, et s'écarte des autres ennemis. Sans ligne de
##   tir (un rocher entre eux), il continue d'avancer (et contourne).
## - ANNONCE (télégraphe) : immobile, il s'allume pendant `telegraph_time` ; il
##   suit la cible pendant la première partie (`telegraph_track_ratio`), puis
##   sa visée est figée : bouger à ce moment-là fait rater l'attaque.
## - ATTAQUE : `salvos` salves, une toutes les `salvo_interval` s ; chaque type
##   dit ce qu'est une salve en redéfinissant `_fire_salvo()`.
## - RECUPERE : `recover_time` s immobile après l'attaque.
## Entre deux attaques : au moins `data.attack_cooldown` s, comptées depuis le
## début de l'attaque.

enum State { CHERCHE_CIBLE, APPROCHE, ANNONCE, ATTAQUE, RECUPERE }

const ENEMY_BULLET := preload("res://scenes/enemy_bullet.tscn")

## Trop près de la cible (m, au bord pour un bâtiment) : il recule.
@export var min_range := 8.0
@export var telegraph_time := 0.6   ## durée de l'annonce (s)
## Part de l'annonce pendant laquelle il suit la cible ; ensuite sa visée est figée.
@export_range(0.0, 1.0) var telegraph_track_ratio := 0.5
@export var salvos := 1             ## nombre de salves d'une attaque
@export var salvo_interval := 0.15  ## temps entre deux salves (s)
@export var recover_time := 0.5     ## immobilité après l'attaque (s)
## Angle maximal (degrés) entre l'avant et la cible pour lancer l'annonce.
@export var attack_angle_deg := 15.0
## Pendant l'approche, il réévalue sa cible toutes les `retarget_interval` s.
@export var retarget_interval := 0.5

@export_group("Projectiles")
@export var projectile_speed := 15.0    ## m/s, lents et visibles
@export var projectile_lifetime := 3.0  ## s : portée = vitesse × durée
@export var projectile_size := 0.5      ## diamètre visible (m)
## Hauteur de départ des projectiles au-dessus de l'origine de l'ennemi (m).
@export var muzzle_height := 0.3

var state := State.CHERCHE_CIBLE
var _state_time := 0.0
var _cooldown_left := 0.0
var _retarget_left := 0.0
var _salvos_done := 0
var _aim := Vector3.ZERO  # point visé (monde), figé pendant la fin de l'annonce


func _physics_process(delta: float) -> void:
	# Accélérateur (structure ennemie) : toutes les minuteries d'attaque vont plus vite.
	_update_state(delta * attack_speed_scale())
	super(delta)


func _set_state(s: State) -> void:
	state = s
	_state_time = 0.0
	_set_glow(0.0)
	if s == State.ATTAQUE:
		_salvos_done = 0
		_cooldown_left = data.attack_cooldown if data else 3.0


func _update_state(delta: float) -> void:
	_state_time += delta
	_cooldown_left = maxf(_cooldown_left - delta, 0.0)
	if target != null and not is_target_alive(target):
		target = null
	match state:
		State.CHERCHE_CIBLE:
			target = find_target()
			if target:
				_set_state(State.APPROCHE)
		State.APPROCHE:
			_retarget_left -= delta
			if _retarget_left <= 0.0:
				_retarget_left = retarget_interval
				target = find_target()
			if target == null:
				_set_state(State.CHERCHE_CIBLE)
				return
			_aim = aim_point()
			_update_detour(delta, _aim, true)
			if _cooldown_left <= 0.0 and distance_to_target() <= _attack_range() \
					and absf(angle_to_point(_aim)) <= deg_to_rad(attack_angle_deg) \
					and _can_hit(_aim):
				_set_state(State.ANNONCE)
		State.ANNONCE:
			if target and _state_time < telegraph_time * telegraph_track_ratio:
				_aim = aim_point()
			var t := _state_time / maxf(telegraph_time, 0.01)
			_set_glow(0.5 + 0.5 * sin(t * TAU * 3.0))
			if _state_time >= telegraph_time:
				_set_state(State.ATTAQUE)
		State.ATTAQUE:
			while _salvos_done < salvos and _state_time >= _salvos_done * salvo_interval:
				_fire_salvo(_salvos_done)
				_salvos_done += 1
			if _salvos_done >= salvos:
				_set_state(State.RECUPERE)
		State.RECUPERE:
			if _state_time >= recover_time:
				_set_state(State.CHERCHE_CIBLE)


func _attack_range() -> float:
	return data.attack_range if data else 15.0


## Peut-il toucher `point` d'ici ? Par défaut : ligne de tir dégagée.
func _can_hit(point: Vector3) -> bool:
	return has_line_of_fire(point, muzzle_height)


## Point visé : le centre d'un perso (à hauteur de son origine), ou le bord d'un
## bâtiment (objectif) de notre côté, à 1 m du sol.
func aim_point() -> Vector3:
	if target == null:
		return global_position
	if not target.has_method("get_radius"):
		return target.global_position
	var up: Vector3 = target.global_basis.y
	var from := global_position - target.global_position
	from = (from - up * from.dot(up)).normalized()
	return target.global_position + from * target.get_radius() + up * 1.0


## Une salve de l'attaque (n = 0 pour la première). À redéfinir.
func _fire_salvo(_n: int) -> void:
	pass


## Tire un projectile ennemi vers `point`, dévié de `angle_deg` degrés à plat
## (+ = vers la gauche). Il suit la courbure de la lune (bullet.gd) et monte ou
## descend juste ce qu'il faut pour arriver à la hauteur du point.
func fire_projectile(point: Vector3, angle_deg := 0.0) -> Node3D:
	var up := get_up()
	var to := point - global_position
	to = (to - up * to.dot(up))
	var dist := to.length()
	var dir := to.normalized() if dist > 0.01 else (-global_basis.z - up * (-global_basis.z).dot(up)).normalized()
	dir = dir.rotated(up, deg_to_rad(angle_deg))
	var start := global_position + up * muzzle_height + dir * 0.8
	var center := planet.global_position
	var climb := 0.0
	if dist > 0.5:
		var rise := point.distance_to(center) - start.distance_to(center)
		climb = projectile_speed * rise / dist
	var b := ENEMY_BULLET.instantiate()
	b.add_to_group("enemy_projectiles")  # le bouclier du joueur les détruit
	b.planet = planet
	b.shooter = self
	b.direction = dir
	b.speed = projectile_speed
	b.climb_speed = climb
	b.lifetime = projectile_lifetime
	b.damage = data.damage if data else 5.0
	b.scale = Vector3.ONE * projectile_size  # la scène fait 1 m de diamètre
	get_parent().add_child(b)
	b.global_position = start
	return b


func _get_move_input() -> Vector2:
	if state != State.APPROCHE or target == null:
		return Vector2.ZERO
	var sep := _separation_strafe()
	var d := distance_to_target()
	if d > _attack_range() * 0.9 or not _can_hit(_aim):
		return Vector2(sep, 1.0)
	if d < min_range:
		return Vector2(sep, -0.6)
	return Vector2(sep, 0.0)


func _get_turn_angle(delta: float) -> float:
	if state == State.APPROCHE and _detour_left > 0.0:
		return _detour_turn(delta)
	if target and (state == State.APPROCHE or state == State.ANNONCE):
		return turn_toward(_aim, delta)
	return 0.0
