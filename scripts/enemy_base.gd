class_name EnemyBase
extends PlanetWalker
## Base commune des ennemis (docs/conception.md §5) : statistiques lues dans
## `data` (EnemyData), PV (nœud Health), cible actuelle, rotation vers la
## cible sur la sphère, mort.
## Les types d'ennemis (enemy_melee.gd…) héritent de ce script et décident
## quoi faire de leur cible.

## Émis juste avant de disparaître, quand l'ennemi meurt.
signal killed(enemy: EnemyBase)

## Statistiques du type. Vide = on garde les valeurs de la scène.
@export var data: EnemyData
@export var telegraph_color := Color(1.0, 1.0, 0.85)  ## lueur de l'annonce
## Contournement : bloqué contre un obstacle (rocher, bâtiment) pendant
## l'approche, il longe l'obstacle du côté de la cible jusqu'à ce que le
## chemin soit libre sur `detour_clear_distance` m, au plus `detour_time` s.
@export var detour_time := 3.0
@export var detour_clear_distance := 6.0
## Écartement : un autre ennemi à moins de `separation_radius` m (à plat) le
## pousse de côté, pour qu'ils ne fassent pas la queue l'un derrière l'autre.
@export var separation_radius := 3.0
## Force de cet écartement (0 = aucun, 1 = pas de côté à pleine vitesse).
@export_range(0.0, 2.0) var separation_strength := 1.0

var target: Node3D = null   # ce que l'ennemi poursuit : un objectif ou un joueur
var health: Health = null
var _aggro_player: Node3D = null   # joueur qui l'a touché récemment
var _aggro_left := 0.0             # temps restant de cette agro (s)
var _visual: Node3D = null
var _visual_scale := Vector3.ONE    # échelle de repos du visuel (Larve : plus petite)
var _materials: Array[StandardMaterial3D] = []
var _detour_dir := Vector3.ZERO    # direction du contournement (monde)
var _detour_left := 0.0            # temps de contournement restant (s)
var _buffs := {}                   # type de buff → structures qui le donnent
var _base_move_speed := 0.0        # vitesse de marche sans buff (m/s)
var _shield_granted := false       # le Générateur ne donne son bouclier qu'une fois
var _shield_max := 0.0
var _shield_store := 0.0           # bouclier restant, gardé hors du rayon
var _shield_mesh: MeshInstance3D = null
var _shield_mat: StandardMaterial3D = null
var _shield_flash := 0.0
var _speed_ring: MeshInstance3D = null


func _ready() -> void:
	super()
	health = get_node_or_null("Health") as Health
	if data:
		var variation := randf_range(-data.speed_variation, data.speed_variation)
		move_speed = data.move_speed * (1.0 + variation)
		turn_speed = data.turn_speed
		if health:
			health.max_hp = data.max_hp
			health.hp = data.max_hp
	_base_move_speed = move_speed
	if health:
		health.died.connect(_on_died)
		health.damaged.connect(_on_damaged)
		health.shield_hit.connect(_on_shield_hit)
	_visual = get_node_or_null("Visuel") as Node3D
	if _visual:
		_visual_scale = _visual.scale
	# Matériaux propres à cet ennemi (pour faire clignoter lui seul) ; le corps
	# prend la couleur du type.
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


## Lueur de l'annonce : 0 = éteinte, 1 = pleine.
func _set_glow(amount: float) -> void:
	for mat in _materials:
		mat.emission_enabled = amount > 0.0
		mat.emission = telegraph_color
		mat.emission_energy_multiplier = amount * 3.0


## Bloqué contre un mur (pas un autre perso) : on longe le mur du côté de
## `point`, jusqu'à ce que le chemin vers lui soit libre sur
## `detour_clear_distance` m (au plus `detour_time` s). `allowed` = faux : pas de
## nouveau contournement (en recul, ou contre le bâtiment qu'on attaque).
func _update_detour(delta: float, point: Vector3, allowed := true) -> void:
	if _detour_left > 0.0:
		_detour_left = maxf(_detour_left - delta, 0.0)
		if target and detour_time - _detour_left > 0.2 and _path_clear(point):
			_detour_left = 0.0
	if target == null or not is_on_wall() or not allowed:
		return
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
	var to := point - global_position
	var side := along.dot(_detour_dir) if _detour_left > 0.0 else along.dot(to)
	if side < 0.0:
		along = -along
	_detour_dir = (along + n * 0.1).normalized()
	if _detour_left <= 0.0:
		_detour_left = detour_time


## Le chemin droit vers `point` est-il libre (pas de mur) sur les prochains
## detour_clear_distance m ? Rayon à hauteur du corps, sur la couche monde.
func _path_clear(point: Vector3) -> bool:
	var up := get_up()
	var to := point - global_position
	to = (to - up * to.dot(up)).normalized()
	var from := global_position + up * 0.5
	var mask := CollisionLayers.MONDE | CollisionLayers.STRUCTURES_ENNEMIES
	var query := PhysicsRayQueryParameters3D.create(from, from + to * detour_clear_distance, mask, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Rotation de ce frame pendant un contournement (0 s'il n'y en a pas).
func _detour_turn(delta: float) -> float:
	return turn_toward(global_position + _detour_dir * 10.0, delta)


## Pas de côté (-1..1, entrée x de _get_move_input) qui l'écarte des autres
## ennemis à moins de `separation_radius` m. Ceux en passage libre (is_ghost)
## sont ignorés : on les traverse.
func _separation_strafe() -> float:
	if separation_strength <= 0.0:
		return 0.0
	var up := get_up()
	var fwd := -global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var right := fwd.cross(up)
	var push := 0.0
	for e in get_tree().get_nodes_in_group("enemies"):
		if e == self or not (e is Node3D):
			continue
		if e.has_method("is_ghost") and e.is_ghost():
			continue
		var away: Vector3 = global_position - (e as Node3D).global_position
		away -= up * away.dot(up)
		var d := away.length()
		if d >= separation_radius:
			continue
		var side := away.dot(right) / maxf(d, 0.001)
		if absf(side) < 0.2:
			# Pile devant ou derrière : on choisit un côté fixe propre à la paire,
			# pour que les deux ne partent pas du même côté.
			side = 1.0 if get_instance_id() > e.get_instance_id() else -1.0
		push += side * (1.0 - d / separation_radius)
	return clampf(push * separation_strength * 2.0, -1.0, 1.0)


## Pour les tireurs : la ligne
## de tir vers `point` est-elle dégagée du décor ? (Le bâtiment visé compte
## comme dégagé.) `from_height` = hauteur de départ au-dessus de l'origine.
func has_line_of_fire(point: Vector3, from_height := 0.3) -> bool:
	var up := get_up()
	var from := global_position + up * from_height
	var query := PhysicsRayQueryParameters3D.create(from, point, CollisionLayers.MONDE, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return true
	return target != null and target.has_method("owns_body") and target.owns_body(hit.collider)


func _physics_process(delta: float) -> void:
	_aggro_left = maxf(_aggro_left - delta, 0.0)
	_update_buff_visuals(delta)
	super(delta)


## Choisit la cible (docs/conception.md §2) :
##   1. le joueur qui l'a touché il y a moins de `aggro_time` s ;
##   2. sinon un joueur à moins de `aggro_range` m ;
##   3. sinon l'objectif intact le plus proche ;
##   4. sans objectif (scènes de test), le joueur vivant le plus proche.
func find_target() -> Node3D:
	if _aggro_left > 0.0 and is_target_alive(_aggro_player):
		return _aggro_player
	var player := _nearest(get_tree().get_nodes_in_group("players"))
	var aggro := data.aggro_range if data else 12.0
	if player and global_position.distance_to(player.global_position) <= aggro:
		return player
	var objective := _nearest(get_tree().get_nodes_in_group("objectives"))
	return objective if objective else player


## Le plus proche des nœuds encore en vie (ou intacts) de la liste.
func _nearest(nodes: Array) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for n in nodes:
		if not is_target_alive(n):
			continue
		var d := distance_to_target(n)
		if d < best_d:
			best_d = d
			best = n
	return best


## Vrai si `t` existe encore et n'est ni mort ni détruit.
func is_target_alive(t: Node) -> bool:
	if t == null or not is_instance_valid(t) or not t.is_inside_tree():
		return false
	var h := t.get_node_or_null("Health") as Health
	return h == null or not h.is_dead()


## Distance (m) jusqu'au bord de `t` : centre à centre pour un perso, au bord du
## bâtiment pour un objectif (qui a get_radius()).
func distance_to_target(t: Node3D = target) -> float:
	if t == null:
		return INF
	var r: float = t.get_radius() if t.has_method("get_radius") else 0.0
	return maxf(global_position.distance_to(t.global_position) - r, 0.0)


## Touché par un joueur : il se tourne vers lui pendant `aggro_time` s.
func _on_damaged(_amount: float, source: Node) -> void:
	if source is Node3D and source.is_in_group("players"):
		_aggro_player = source
		_aggro_left = data.aggro_time if data else 5.0


## Angle (radians, + = vers la gauche) entre notre avant et la direction de
## `point`, mesuré à plat sur la surface de la lune.
func angle_to_point(point: Vector3) -> float:
	var up := get_up()
	var fwd := -global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var to := point - global_position
	to = to - up * to.dot(up)
	if to.length_squared() < 0.0001:
		return 0.0
	return atan2(fwd.cross(to).dot(up), fwd.dot(to))


## Rotation de ce frame pour se tourner vers `point`, limitée par turn_speed.
func turn_toward(point: Vector3, delta: float) -> float:
	var a := angle_to_point(point)
	var step := turn_speed * delta
	return clampf(a, -step, step)


func _on_died(_source: Node) -> void:
	killed.emit(self)
	queue_free()


# --- Buffs des structures ennemies (docs/conception.md §5) -------------------
# Types : "bouclier" (Générateur de bouclier), "vitesse" (Accélérateur). Une
# structure appelle add_buff quand l'ennemi entre dans son rayon, remove_buff
# quand il en sort (ou quand elle est détruite).

## La structure `source` donne le buff `kind`. Pas de cumul : deux structures du
## même type comptent comme une seule.
func add_buff(kind: String, source: Node) -> void:
	var list: Array = _buffs.get(kind, [])
	if source in list:
		return
	list.append(source)
	_buffs[kind] = list
	if list.size() == 1 and kind == "bouclier":
		_shield_on(source)
	_refresh_speed()


func remove_buff(kind: String, source: Node) -> void:
	var list: Array = _buffs.get(kind, [])
	if not (source in list):
		return
	list.erase(source)
	if list.is_empty():
		_buffs.erase(kind)
		if kind == "bouclier":
			_shield_off()
	_refresh_speed()


func has_buff(kind: String) -> bool:
	return _buffs.has(kind)


## Multiplicateur des minuteries d'attaque (annonce, récupération, cadence de
## tir) et de la vitesse de marche : 1 sans Accélérateur.
func attack_speed_scale() -> float:
	var best := 0.0
	for s in _buffs.get("vitesse", []):
		if is_instance_valid(s):
			best = maxf(best, s.speed_bonus)
	return 1.0 + best


## Bouclier restant (0 = aucun, ou hors du rayon d'un Générateur).
func shield_left() -> float:
	return health.shield if health else 0.0


func _refresh_speed() -> void:
	move_speed = _base_move_speed * attack_speed_scale()


## Entrée dans le rayon d'un Générateur : le bouclier n'est donné qu'une fois
## par ennemi ; ce qui en reste revient s'il ressort puis rentre.
func _shield_on(source: Node) -> void:
	if health == null:
		return
	if not _shield_granted:
		_shield_granted = true
		_shield_max = source.shield_amount
		_shield_store = _shield_max
	health.shield = _shield_store


func _shield_off() -> void:
	if health == null:
		return
	_shield_store = health.shield
	health.shield = 0.0


func _on_shield_hit(amount: float, source: Node) -> void:
	_shield_flash = 0.15
	_on_damaged(amount, source)  # un coup sur le bouclier attire aussi l'ennemi


## Bulle du bouclier (plus opaque quand il est plein, éclat quand il est
## touché) et anneau orange sous un ennemi accéléré.
func _update_buff_visuals(delta: float) -> void:
	var shield := shield_left()
	if shield > 0.0 and _shield_mesh == null:
		_make_shield_mesh()
	if _shield_mesh:
		_shield_mesh.visible = shield > 0.0
		_shield_flash = maxf(_shield_flash - delta, 0.0)
		var ratio := shield / maxf(_shield_max, 0.01)
		var a := 0.12 + 0.2 * ratio + (0.4 if _shield_flash > 0.0 else 0.0)
		_shield_mat.albedo_color.a = a
	var fast := has_buff("vitesse")
	if fast and _speed_ring == null:
		_make_speed_ring()
	if _speed_ring:
		_speed_ring.visible = fast
		_speed_ring.rotate_object_local(Vector3.UP, 6.0 * delta)


func _make_shield_mesh() -> void:
	var sphere := SphereMesh.new()
	var r := _body_radius() + 0.3
	sphere.radius = r
	sphere.height = r * 2.0
	_shield_mat = StandardMaterial3D.new()
	_shield_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shield_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shield_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_shield_mat.albedo_color = Color(0.35, 0.85, 1.0, 0.3)
	sphere.material = _shield_mat
	_shield_mesh = MeshInstance3D.new()
	_shield_mesh.name = "BulleBouclier"
	_shield_mesh.mesh = sphere
	_shield_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shield_mesh)


func _make_speed_ring() -> void:
	var torus := TorusMesh.new()
	var r := _body_radius()
	torus.inner_radius = r + 0.1
	torus.outer_radius = r + 0.3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.65, 0.15)
	torus.material = mat
	_speed_ring = MeshInstance3D.new()
	_speed_ring.name = "AnneauVitesse"
	_speed_ring.mesh = torus
	_speed_ring.position = Vector3(0.0, -spawn_height * 0.8, 0.0)
	_speed_ring.scale = Vector3(1.0, 0.4, 1.0)
	_speed_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_speed_ring)


## Rayon approximatif du corps (m), lu sur la forme de la Hurtbox.
func _body_radius() -> float:
	var cs := get_node_or_null("Hurtbox/CollisionShape3D") as CollisionShape3D
	if cs and cs.shape is SphereShape3D:
		return (cs.shape as SphereShape3D).radius
	if cs and cs.shape is CapsuleShape3D:
		var c := cs.shape as CapsuleShape3D
		return maxf(c.radius, c.height * 0.5)
	if cs and cs.shape is BoxShape3D:
		return (cs.shape as BoxShape3D).size.length() * 0.5
	return 0.8
