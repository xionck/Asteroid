extends Node3D
## Traînée de feu posée par la trace brûlante (ability_trail.gd). Une liste de
## flammes au sol ; chacune brûle `lifetime` s. Tous les `tick` s, chaque ennemi
## à moins de `radius` m d'une flamme encore vive perd damage_per_second × tick PV
## (une fois par palier, même s'il touche plusieurs flammes). Elle se libère
## quand elle est fermée et que sa dernière flamme s'est éteinte.

var source: Node = null      # le joueur (dégâts et agro)
var planet: Node3D = null
var lifetime := 2.5
var radius := 1.2
var damage_per_second := 4.0
var tick := 0.25

var _patches: Array = []     # [position (monde), âge (s), visuel]
var _tick_left := 0.0
var _closed := false
var _flame_mat: StandardMaterial3D
var _ground_mat: StandardMaterial3D
var _flame_mesh: CylinderMesh
var _ground_mesh: CylinderMesh


func _ready() -> void:
	_ground_mat = _material(Color(1.0, 0.35, 0.05, 0.55), 2.0)
	_flame_mat = _material(Color(1.0, 0.75, 0.2, 0.85), 4.0)
	_ground_mesh = CylinderMesh.new()
	_ground_mesh.top_radius = radius * 0.8
	_ground_mesh.bottom_radius = radius * 0.8
	_ground_mesh.height = 0.04
	_ground_mesh.material = _ground_mat
	_flame_mesh = CylinderMesh.new()
	_flame_mesh.top_radius = 0.0
	_flame_mesh.bottom_radius = 0.35
	_flame_mesh.height = 0.9
	_flame_mesh.radial_segments = 8
	_flame_mesh.material = _flame_mat


## Ajoute une flamme sous `point` (posée au sol).
func add_patch(point: Vector3) -> void:
	var center := planet.global_position if planet else Vector3.ZERO
	var up := (point - center).normalized()
	var pos := point
	var q := PhysicsRayQueryParameters3D.create(point + up * 2.0, point - up * 4.0, CollisionLayers.MONDE)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		pos = hit.position
	var side := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD).normalized()
	var visual := Node3D.new()
	var ground := MeshInstance3D.new()
	ground.mesh = _ground_mesh
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.add_child(ground)
	var flame := MeshInstance3D.new()
	flame.mesh = _flame_mesh
	flame.position = Vector3(randf_range(-0.3, 0.3), 0.45, randf_range(-0.3, 0.3))
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.add_child(flame)
	add_child(visual)
	visual.global_transform = Transform3D(Basis.looking_at(side, up).rotated(up, randf() * TAU), pos + up * 0.03)
	_patches.append([pos, 0.0, visual])


## Plus de nouvelles flammes : la traînée disparaît avec la dernière.
func close() -> void:
	_closed = true


func patch_count() -> int:
	return _patches.size()


func _physics_process(delta: float) -> void:
	for p in _patches:
		p[1] += delta
		var v: Node3D = p[2]
		var left: float = lifetime - p[1]
		# Flamme qui vacille, puis s'éteint (rétrécit) pendant la dernière demi-seconde.
		var k := clampf(left / 0.5, 0.0, 1.0)
		var flicker := 1.0 + 0.25 * sin(p[1] * 23.0 + v.get_instance_id() % 7)
		v.scale = Vector3(k, k * flicker, k)
	while not _patches.is_empty() and _patches[0][1] >= lifetime:
		var old: Array = _patches.pop_front()
		(old[2] as Node3D).queue_free()
	_tick_left -= delta
	if _tick_left <= 0.0:
		_tick_left = tick
		_burn()
	if _closed and _patches.is_empty():
		queue_free()


func _burn() -> void:
	if _patches.is_empty():
		return
	var src: Node = source if is_instance_valid(source) else null
	for e in get_tree().get_nodes_in_group("enemies"):
		var n := e as Node3D
		if n == null:
			continue
		for p in _patches:
			if n.global_position.distance_to(p[0]) <= radius + 0.8:  # 0,8 m : hauteur et taille de l'ennemi
				var hb := n.get_node_or_null("Hurtbox") as Hurtbox
				if hb:
					hb.hit(damage_per_second * tick, src)
				break


func _material(c: Color, glow: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = Color(c.r, c.g, c.b)
	m.emission_energy_multiplier = glow
	return m
