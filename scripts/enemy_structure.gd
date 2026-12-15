class_name EnemyStructure
extends StaticBody3D
## Structure ennemie de buff (docs/conception.md §5) : un bâtiment alien qui
## tombe du ciel pendant une vague et renforce les ennemis dans son rayon tant
## qu'il n'est pas détruit.
##
## - Chute : il apparaît `drop_height` m au-dessus de sa place et tombe en
##   `drop_time` s ; une ombre au sol annonce l'impact. Invulnérable et sans
##   effet pendant la chute.
## - Aura (`buff_kind` non vide) : chaque ennemi dans le rayon `radius` reçoit le
##   buff (EnemyBase.add_buff), le perd en sortant ou quand la structure meurt.
##   Un rayon lumineux relie la structure à chaque ennemi buffé, et un cercle au
##   sol montre la portée : on voit quoi détruire.
## - Destruction : grosse explosion (scripts/explosion.gd).
##
## Couches : le corps (ce nœud) est sur STRUCTURES_ENNEMIES ; le robot et les
## ennemis s'y cognent, les balles du joueur le traversent mais touchent sa
## Hurtbox (même couche).

signal destroyed(structure: EnemyStructure)

@export var display_name := "Structure"
@export var max_hp := 40.0
@export var color := Color(0.35, 0.85, 1.0)   ## couleur du type (rayons, cercle, lueur)
## Buff donné aux ennemis dans le rayon : "bouclier", "vitesse", ou "" (aucun).
@export var buff_kind := ""
@export var radius := 12.0                    ## rayon de l'aura (m)
@export var shield_amount := 6.0              ## « bouclier » : dégâts absorbés, une fois par ennemi
@export var speed_bonus := 0.3                ## « vitesse » : +30 % de vitesse et de cadence
@export var beam_height := 3.0                ## hauteur du départ des rayons (m)
@export var spin_speed := 1.5                 ## rotation des pièces « Visuel/Tourne » (rad/s)
@export_group("Chute")
@export var drop := true                      ## faux : posé directement (tests)
@export var drop_height := 35.0               ## hauteur de départ (m)
@export var drop_time := 0.9                  ## durée de la chute (s)
@export_group("Explosion")
@export var explosion_radius := 6.0

var health: Health = null
var active := false                           # posé au sol (après la chute)
var _buffed: Array[Node] = []                 # ennemis qui reçoivent le buff
var _aura: Area3D = null
var _ring: MeshInstance3D = null
var _beams: Array[MeshInstance3D] = []
var _beam_mat: StandardMaterial3D = null
var _shadow: MeshInstance3D = null
var _drop_left := 0.0
var _rest := Transform3D.IDENTITY             # place au sol
var _flash := 0.0
var _materials: Array[StandardMaterial3D] = []


func _ready() -> void:
	add_to_group("enemy_structures")
	collision_layer = CollisionLayers.STRUCTURES_ENNEMIES
	collision_mask = 0
	health = get_node_or_null("Health") as Health
	if health:
		health.max_hp = max_hp
		health.hp = max_hp
		health.died.connect(_on_died)
		health.damaged.connect(_on_damaged)
	_collect_materials()
	_beam_mat = StandardMaterial3D.new()
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.albedo_color = Color(color, 0.75)
	if buff_kind != "":
		_make_aura()
	_rest = global_transform
	if drop:
		_start_drop()
	else:
		_land()


## Point de départ des rayons (monde).
func beam_origin() -> Vector3:
	return global_position + global_basis.y * beam_height


## Ennemis qui reçoivent actuellement le buff.
func buffed() -> Array[Node]:
	return _buffed.filter(func(e): return is_instance_valid(e))


## Rayon (m) à plat, pour que les ennemis et le joueur le contournent ou visent
## son bord (comme un objectif).
func get_radius() -> float:
	var cs := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs and cs.shape is CylinderShape3D:
		return (cs.shape as CylinderShape3D).radius
	return 1.5


# --- Chute ------------------------------------------------------------------

func _start_drop() -> void:
	active = false
	_drop_left = drop_time
	if health:
		health.invulnerable = true
	_set_collisions(false)
	global_position = _rest.origin + _rest.basis.y * drop_height
	# Ombre au sol qui grandit jusqu'à l'impact.
	_shadow = MeshInstance3D.new()
	_shadow.name = "Ombre"
	var disk := CylinderMesh.new()
	disk.top_radius = get_radius() + 1.0
	disk.bottom_radius = disk.top_radius
	disk.height = 0.05
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.darkened(0.6), 0.6)
	disk.material = mat
	_shadow.mesh = disk
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shadow)
	_shadow.top_level = true
	_shadow.global_transform = Transform3D(_rest.basis, _rest.origin + _rest.basis.y * 0.08)
	_shadow.scale = Vector3(0.2, 1.0, 0.2)


func _land() -> void:
	active = true
	global_transform = _rest
	if health:
		health.invulnerable = false
	_set_collisions(true)
	if _shadow:
		_shadow.queue_free()
		_shadow = null
	if _aura:
		_aura.set_deferred("monitoring", true)
	if _ring:
		_ring.visible = true
	_on_landed()


## À surcharger : la structure vient de se poser (le Nid commence à pondre…).
func _on_landed() -> void:
	pass


func _set_collisions(on: bool) -> void:
	collision_layer = CollisionLayers.STRUCTURES_ENNEMIES if on else 0
	var hb := get_node_or_null("Hurtbox") as Area3D
	if hb:
		hb.monitorable = on


func _physics_process(delta: float) -> void:
	if _drop_left > 0.0:
		_drop_left = maxf(_drop_left - delta, 0.0)
		var t := 1.0 - _drop_left / maxf(drop_time, 0.01)
		var h := drop_height * (1.0 - t * t)  # accélère en tombant
		global_position = _rest.origin + _rest.basis.y * h
		if _shadow:
			var s := lerpf(0.2, 1.0, t)
			_shadow.scale = Vector3(s, 1.0, s)
		if _drop_left <= 0.0:
			_land()
		return
	if not active:
		return
	_update_beams()
	var spin := get_node_or_null("Visuel/Tourne") as Node3D
	if spin:
		spin.rotate_object_local(Vector3.UP, spin_speed * delta)
	_flash = maxf(_flash - delta, 0.0)
	for m in _materials:
		m.emission_energy_multiplier = 1.0 + (4.0 if _flash > 0.0 else 0.0)


# --- Aura -------------------------------------------------------------------

func _make_aura() -> void:
	_aura = Area3D.new()
	_aura.name = "Aura"
	_aura.collision_layer = CollisionLayers.ZONES
	_aura.collision_mask = CollisionLayers.ENNEMIS
	_aura.monitorable = false
	_aura.monitoring = false
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	shape.shape = sphere
	_aura.add_child(shape)
	_aura.body_entered.connect(_on_body_entered)
	_aura.body_exited.connect(_on_body_exited)
	add_child(_aura)
	# Cercle au sol : la portée de l'aura.
	_ring = MeshInstance3D.new()
	_ring.name = "Portee"
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.15
	torus.outer_radius = radius
	torus.rings = 96
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color, 0.55)
	torus.material = mat
	_ring.mesh = torus
	_ring.scale = Vector3(1.0, 0.3, 1.0)
	_ring.position = Vector3(0.0, 0.1, 0.0)
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)


func _on_body_entered(body: Node3D) -> void:
	if not active or not (body is EnemyBase) or body in _buffed:
		return
	_buffed.append(body)
	body.add_buff(buff_kind, self)


func _on_body_exited(body: Node3D) -> void:
	if not (body in _buffed):
		return
	_buffed.erase(body)
	if is_instance_valid(body):
		body.remove_buff(buff_kind, self)


## Un rayon fin (cylindre étiré) de la structure à chaque ennemi buffé.
func _update_beams() -> void:
	_buffed = buffed()
	while _beams.size() < _buffed.size():
		var beam := MeshInstance3D.new()
		beam.name = "Rayon"
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.06
		cyl.bottom_radius = 0.06
		cyl.height = 1.0
		cyl.radial_segments = 6
		cyl.rings = 1
		cyl.material = _beam_mat
		beam.mesh = cyl
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam.top_level = true
		add_child(beam)
		_beams.append(beam)
	var from := beam_origin()
	for i in _beams.size():
		var beam := _beams[i]
		beam.visible = i < _buffed.size()
		if not beam.visible:
			continue
		var to := (_buffed[i] as Node3D).global_position
		var v := to - from
		var length := v.length()
		if length < 0.01:
			beam.visible = false
			continue
		var y := v / length
		var x := y.cross(Vector3.UP if absf(y.y) < 0.9 else Vector3.RIGHT).normalized()
		var z := x.cross(y)
		beam.global_transform = Transform3D(Basis(x, y * length, z), from + v * 0.5)


## Nombre de rayons affichés (tests).
func beam_count() -> int:
	return _beams.filter(func(b): return b.visible).size()


# --- Dégâts et destruction ---------------------------------------------------

func _collect_materials() -> void:
	var visual := get_node_or_null("Visuel")
	if visual == null:
		return
	for m in visual.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		var mat := mi.get_active_material(0) as StandardMaterial3D
		if mat and mat.emission_enabled:
			mat = mat.duplicate()
			mi.material_override = mat
			_materials.append(mat)


func _on_damaged(_amount: float, _source: Node) -> void:
	_flash = 0.1


func _on_died(_source: Node) -> void:
	for e in buffed():
		e.remove_buff(buff_kind, self)
	_buffed.clear()
	var boom := preload("res://scripts/explosion.gd").new()
	boom.radius = explosion_radius
	boom.color = color
	get_parent().add_child(boom)
	boom.global_transform = global_transform
	destroyed.emit(self)
	queue_free()
