class_name Objective
extends Node3D
## Objectif à protéger (docs/conception.md §2) : un bâtiment de la base lunaire
## qui a des PV. Les ennemis l'attaquent ; quand tous les objectifs sont
## détruits, la partie est perdue (GameState).
##
## Le bâtiment lui-même vit dans decor.tscn (généré par props.py) : ce nœud
## s'y accroche (`building`), se place sur lui et règle sa Hurtbox à sa taille.

## Émis quand les PV tombent à 0.
signal destroyed(objective: Objective)

## Le bâtiment du décor à protéger (ex. Decor/Structures/dome_01).
@export var building: NodePath
@export var display_name := "Objectif"   ## nom affiché dans le HUD
@export var max_hp := 300.0
## Marge ajoutée autour du bâtiment pour la zone qui reçoit les coups (m).
@export var hurtbox_margin := 0.5
@export var hit_flash_color := Color(1.0, 0.25, 0.15, 0.45)  ## éclat rouge quand il est touché
@export var hit_flash_time := 0.15
@export var alert_time := 2.5  ## durée de l'alerte HUD après un coup (s)
@export var ruin_color := Color(0.05, 0.04, 0.04, 0.8)       ## voile sombre une fois détruit

var health: Health = null
## Rayon (m) du bâtiment à plat (son plus petit demi-côté) : les ennemis
## mesurent leur distance au bord avec. Bâtiment allongé : par le bout, ils
## arrivent un peu plus près avant d'attaquer, et le heurt compte aussi.
var radius := 2.0
var outer_radius := 2.0  # plus grand demi-côté : la Hurtbox couvre tout le bâtiment
var height := 4.0
## Temps restant (s) de l'alerte « attaqué » affichée par le HUD après un coup.
var alert_left := 0.0

var _building: Node3D = null
var _meshes: Array[GeometryInstance3D] = []
var _flash: StandardMaterial3D = null
var _flash_left := 0.0


func _ready() -> void:
	add_to_group("objectives")
	_building = get_node_or_null(building) as Node3D
	if _building:
		global_transform = _building.global_transform
		_measure_building()
	health = get_node_or_null("Health") as Health
	if health:
		health.max_hp = max_hp
		health.hp = max_hp
		health.damaged.connect(_on_damaged)
		health.died.connect(_on_died)
	var shape := get_node_or_null("Hurtbox/CollisionShape3D") as CollisionShape3D
	if shape:
		var cyl := CylinderShape3D.new()
		cyl.radius = outer_radius + hurtbox_margin
		cyl.height = height + hurtbox_margin
		shape.shape = cyl
		shape.position = Vector3(0.0, height * 0.5, 0.0)
	_flash = StandardMaterial3D.new()
	_flash.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash.albedo_color = hit_flash_color


## Taille du bâtiment (dans son repère : origine au sol, +Y en haut).
func _measure_building() -> void:
	var inv := _building.global_transform.affine_inverse()
	var box := AABB()
	var first := true
	for n in _building.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		_meshes.append(mi)
		var b := (inv * mi.global_transform) * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if first:
		return
	# Demi-côtés à plat, depuis l'origine du bâtiment.
	var hx := maxf(absf(box.position.x), absf(box.end.x))
	var hz := maxf(absf(box.position.z), absf(box.end.z))
	radius = minf(hx, hz)
	outer_radius = maxf(hx, hz)
	height = maxf(box.end.y, 1.0)


func is_destroyed() -> bool:
	return health != null and health.is_dead()


func get_radius() -> float:
	return radius


## Ce corps physique (touché par une charge) fait-il partie du bâtiment ?
func owns_body(body: Node) -> bool:
	return body != null and _building != null and (body == _building or _building.is_ancestor_of(body))


func _process(delta: float) -> void:
	alert_left = maxf(alert_left - delta, 0.0)
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0 and not is_destroyed():
			_set_overlay(null)


func _on_damaged(_amount: float, _source: Node) -> void:
	alert_left = alert_time
	if is_destroyed():
		return
	_flash_left = hit_flash_time
	_set_overlay(_flash)


func _on_died(_source: Node) -> void:
	# Il reste dans le groupe « objectives » (le HUD l'affiche détruit) :
	# les ennemis filtrent avec is_destroyed().
	var ruin := StandardMaterial3D.new()
	ruin.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ruin.albedo_color = ruin_color
	_set_overlay(ruin)
	var hb := get_node_or_null("Hurtbox") as Area3D
	if hb:
		hb.set_deferred("monitorable", false)
	destroyed.emit(self)


func _set_overlay(mat: Material) -> void:
	for m in _meshes:
		if is_instance_valid(m):
			m.material_overlay = mat
