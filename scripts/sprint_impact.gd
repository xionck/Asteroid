extends Node
## Sprint offensif (docs/conception.md §4, décidé) : pendant le sprint (et le
## freinage qui suit, tant que le robot va plus vite que la marche), le robot
## traverse les ennemis au lieu de s'y cogner. Chaque ennemi traversé prend
## `damage` une fois par sprint et est éjecté sur le côté (`knockback_speed`).
## Pas de touche ni de coût en plus : c'est le sprint lui-même (Maj).
## Nœud enfant de `Pouvoirs`, à côté des Ability.

@export var display_name := "Sprint offensif"
## Équipé pour cette partie (panneau d'équipement). Désactivé : sprint normal.
@export var enabled := true
@export var damage := 3.0             ## dégâts à chaque ennemi traversé (un Mêlée en a 3)
@export var hit_radius := 2.0         ## distance à plat entre l'ennemi et le trajet du robot pour toucher (m)
## Écart de hauteur maximal pour toucher (m) : le robot soulevé par le relief
## touche encore un ennemi bas, mais pas un ennemi qu'il survole de haut.
@export var hit_height := 3.0
@export var knockback_speed := 14.0   ## vitesse de l'éjection (m/s)
## Part de l'éjection vers l'avant du sprint (le reste part sur le côté).
@export_range(0.0, 1.0) var knockback_forward := 0.3

var player: CharacterBody3D = null
var _hit := {}            # ennemis déjà touchés pendant ce sprint
var _passing: Array = []  # ennemis traversés (exceptions de collision actives)
var _was_sprinting := false
var _prev_pos := Vector3.INF  # position du robot au frame précédent (trajet balayé)


func _ready() -> void:
	player = get_parent().get_parent() as CharacterBody3D


func _physics_process(_delta: float) -> void:
	var on: bool = enabled and player.is_sprinting()
	if on and not _was_sprinting:
		_hit.clear()
		_prev_pos = Vector3.INF
	if on:
		_pass_through()
		_strike()
	elif _was_sprinting:
		_end_pass_through()
	_was_sprinting = on
	_prev_pos = player.global_position if on else Vector3.INF


## Le robot traverse les ennemis pendant le sprint (exceptions de collision dans
## les deux sens, ajoutées pour les nouveaux ennemis à chaque frame).
func _pass_through() -> void:
	for e in get_tree().get_nodes_in_group("enemies"):
		if e is PhysicsBody3D and not _passing.has(e):
			player.add_collision_exception_with(e)
			e.add_collision_exception_with(player)
			_passing.append(e)
			var cb := _forget.bind(e)
			if not e.tree_exiting.is_connected(cb):
				e.tree_exiting.connect(cb, CONNECT_ONE_SHOT)


func _end_pass_through() -> void:
	for e in _passing:
		if is_instance_valid(e):
			player.remove_collision_exception_with(e)
			e.remove_collision_exception_with(player)
			# Débranché ici : sinon, au sprint suivant, on le brancherait une 2e fois.
			var cb := _forget.bind(e)
			if e.tree_exiting.is_connected(cb):
				e.tree_exiting.disconnect(cb)
	_passing.clear()


func _strike() -> void:
	var up: Vector3 = player.get_up()
	var dir := player.velocity - up * player.velocity.dot(up)
	if dir.length_squared() < 0.01:
		dir = -player.global_basis.z
	dir = dir.normalized()
	var right := dir.cross(up)
	for e in get_tree().get_nodes_in_group("enemies"):
		var body := e as CharacterBody3D
		if body == null or _hit.has(body) or body.is_queued_for_deletion():
			continue
		var d := _flat_to_path(body.global_position, up)
		if d.x > hit_radius or d.y > hit_height:
			continue
		_hit[body] = true
		# Éjecté du côté où il se trouve par rapport à la trajectoire du robot.
		var rel := body.global_position - player.global_position
		var side := right if rel.dot(right) >= 0.0 else -right
		var push := (side * (1.0 - knockback_forward) + dir * knockback_forward).normalized()
		var eup := up
		if "planet" in body and body.planet:
			eup = (body.global_position - body.planet.global_position).normalized()
		body.velocity = push * knockback_speed + eup * 3.0
		var hb := body.get_node_or_null("Hurtbox") as Hurtbox
		if hb:
			hb.hit(damage, player)


## Un ennemi traversé disparaît (tué) : on retire son exception de collision.
func _forget(e: Node) -> void:
	if _passing.has(e):
		player.remove_collision_exception_with(e)
		_passing.erase(e)


## Distance à plat (m) entre `p` et le trajet du robot ce frame (de `_prev_pos`
## à sa position), et écart de hauteur.
func _flat_to_path(p: Vector3, up: Vector3) -> Vector2:
	var b: Vector3 = player.global_position
	var a: Vector3 = _prev_pos if _prev_pos != Vector3.INF else b
	var ab := b - a
	ab -= up * ab.dot(up)
	var ap := p - a
	var h := absf(ap.dot(up))
	ap -= up * ap.dot(up)
	var t := clampf(ap.dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return Vector2((ap - ab * t).length(), h)
