extends Node3D
## Zone d'attaque au sol de l'ennemi AOE (docs/conception.md §5) : un disque
## rouge marque la zone, un disque intérieur grandit jusqu'à l'explosion
## (`delay` s), puis tout ce qui est dedans prend `damage` : joueurs et
## objectifs (au bord du bâtiment). Les ennemis ne sont pas touchés.

signal exploded(zone: Node3D)

@export var radius := 4.0
@export var delay := 1.5
@export var damage := 20.0
@export var color := Color(1.0, 0.25, 0.1)
## Marge ajoutée au rayon pour un joueur (m) : la taille de son corps.
@export var player_margin := 0.6

var source: Node = null   # l'ennemi qui l'a lancée (peut mourir avant l'explosion)
var _t := 0.0
var _done := false
var _outer: MeshInstance3D
var _inner: MeshInstance3D
var _inner_mat: StandardMaterial3D


func _ready() -> void:
	_outer = _disk(radius, Color(color, 0.25), 0.02)
	_inner = _disk(radius, Color(color, 0.55), 0.04)
	_inner_mat = _inner.material_override as StandardMaterial3D
	_inner.scale = Vector3(0.01, 1.0, 0.01)


## Pose la zone au sol sous `point` (rayon vers le centre de la planète).
func place(planet: Node3D, point: Vector3) -> void:
	var center := planet.global_position
	var up := (point - center).normalized()
	var pos := point
	var q := PhysicsRayQueryParameters3D.create(point + up * 10.0, center, CollisionLayers.MONDE)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		pos = hit.position
	var side := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD).normalized()
	global_transform = Transform3D(Basis.looking_at(side, up), pos + up * 0.05)


func _physics_process(delta: float) -> void:
	_t += delta
	if not _done:
		var k := clampf(_t / maxf(delay, 0.01), 0.0, 1.0)
		_inner.scale = Vector3(maxf(k, 0.01), 1.0, maxf(k, 0.01))
		if _t >= delay:
			_explode()
	elif _t >= delay + 0.3:
		queue_free()
	else:
		var fade := 1.0 - (_t - delay) / 0.3
		_inner_mat.albedo_color = Color(1.0, 0.85, 0.4, 0.9 * fade)


func _explode() -> void:
	_done = true
	_inner.scale = Vector3.ONE * 1.1
	_inner_mat.emission_enabled = true
	_inner_mat.emission = Color(1.0, 0.6, 0.2)
	_inner_mat.emission_energy_multiplier = 4.0
	_outer.visible = false
	var src: Node = source if is_instance_valid(source) else null
	for p in get_tree().get_nodes_in_group("players"):
		if _flat_distance((p as Node3D).global_position) <= radius + player_margin:
			_hit(p, src)
	for o in get_tree().get_nodes_in_group("objectives"):
		var r: float = o.get_radius() if o.has_method("get_radius") else 0.0
		if _flat_distance((o as Node3D).global_position) - r <= radius:
			_hit(o, src)
	exploded.emit(self)


func _hit(n: Node, src: Node) -> void:
	var hb := n.get_node_or_null("Hurtbox") as Hurtbox
	if hb and hb.monitorable:
		hb.hit(damage, src)


## Distance à plat entre le centre de la zone et `pos`.
func _flat_distance(pos: Vector3) -> float:
	var up := global_basis.y
	var v := pos - global_position
	return (v - up * v.dot(up)).length()


func _disk(r: float, c: Color, h: float) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r
	mesh.bottom_radius = r
	mesh.height = h
	mesh.radial_segments = 48
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = c
	mat.no_depth_test = false
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi
