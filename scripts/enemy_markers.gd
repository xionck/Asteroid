extends Control
## Repères des ennemis (HUD) : où sont les ennemis qu'on ne voit pas.
##
## Chaque ennemi (groupe `enemies`) ou structure ennemie (`enemy_structures`)
## hors de l'écran, ou caché derrière la courbure de la lune, a un repère sur un
## ovale autour du centre de l'écran, dans sa direction vue de dessus (en haut =
## devant le robot, en bas = derrière, sur les côtés = à gauche / à droite) :
##   - ennemi : une flèche de la couleur de son type ;
##   - structure : un losange de sa couleur, plus gros (c'est elle qu'il faut détruire).
## Plus il est proche, plus le repère est grand et opaque. Au-delà de
## `max_distance` m, rien. Les ennemis visibles à l'écran n'ont pas de repère.

@export var max_distance := 120.0      ## au-delà, pas de repère (m)
@export var near_distance := 15.0      ## à cette distance ou moins : taille et opacité pleines (m)
@export var ring_margin := Vector2(70, 60)  ## distance de l'ovale aux bords de l'écran (px)
@export var arrow_size := 20.0         ## taille d'une flèche proche (px)
@export var structure_size := 26.0     ## taille d'un losange de structure proche (px)
@export var min_scale := 0.6          ## taille d'un repère au loin (× la taille proche)
@export var min_alpha := 0.5          ## opacité d'un repère au loin
## Marge (px) : un ennemi projeté si près du bord compte comme hors écran.
@export var screen_margin := 30.0

var _player: Node3D = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_player = owner as Node3D


func _process(_delta: float) -> void:
	queue_redraw()


## Repères à dessiner : [position écran, direction, couleur, structure ?, proximité 0..1].
func markers() -> Array:
	var out := []
	var cam := get_viewport().get_camera_3d()
	if cam == null or _player == null:
		return out
	var planet := get_tree().get_first_node_in_group("planets") as Node3D
	if planet == null:
		return out
	var rect := get_viewport_rect()
	if rect.size.x < 2.0 * ring_margin.x or rect.size.y < 2.0 * ring_margin.y:
		return out  # fenêtre minuscule (tests sans écran)
	var center := rect.size * 0.5
	var radii := center - ring_margin
	var visible_rect := rect.grow(-screen_margin)
	var up: Vector3 = (_player.global_position - planet.global_position).normalized()
	# Avant et droite de la caméra, à plat sur la lune : la boussole des repères.
	var fwd := -cam.global_basis.z
	fwd = fwd - up * fwd.dot(up)
	if fwd.length_squared() < 0.0001:
		fwd = -_player.global_basis.z
	fwd = fwd.normalized()
	var right := fwd.cross(up)
	var ground_r := _player.global_position.distance_to(planet.global_position) - 1.5
	var nodes := get_tree().get_nodes_in_group("enemies") + get_tree().get_nodes_in_group("enemy_structures")
	for n in nodes:
		var e := n as Node3D
		if e == null or not e.is_inside_tree() or e.is_queued_for_deletion():
			continue
		var h := e.get_node_or_null("Health") as Health
		if h and h.is_dead():
			continue
		var d := _player.global_position.distance_to(e.global_position)
		if d > max_distance:
			continue
		var p := e.global_position + e.global_basis.y * 0.8
		if _on_screen(cam, p, visible_rect) and not _behind_moon(cam.global_position, p, planet.global_position, ground_r):
			continue  # on le voit : pas de repère
		var flat := e.global_position - _player.global_position
		flat -= up * flat.dot(up)
		var dir2 := Vector2(flat.dot(right), -flat.dot(fwd))  # écran : y vers le bas
		if dir2.length_squared() < 0.0001:
			dir2 = Vector2.UP
		dir2 = dir2.normalized()
		var pos := center + Vector2(dir2.x * radii.x, dir2.y * radii.y)
		var near := 1.0 - clampf((d - near_distance) / maxf(max_distance - near_distance, 0.01), 0.0, 1.0)
		var is_structure := e is EnemyStructure
		out.append([pos, dir2, _color_of(e), is_structure, near])
	return out


func _draw() -> void:
	for m in markers():
		var pos: Vector2 = m[0]
		var dir: Vector2 = m[1]
		var near: float = m[4]
		var scale := lerpf(min_scale, 1.0, near)
		var c: Color = m[2]
		c.a = lerpf(min_alpha, 0.95, near)
		var outline := Color(0, 0, 0, c.a)
		var side := Vector2(-dir.y, dir.x)
		var pts: PackedVector2Array
		if m[3]:
			var s := structure_size * scale
			pts = PackedVector2Array([pos + dir * s, pos + side * s * 0.7, pos - dir * s * 0.7, pos - side * s * 0.7])
		else:
			var s := arrow_size * scale
			pts = PackedVector2Array([pos + dir * s, pos - dir * s * 0.6 + side * s * 0.75,
					pos - dir * s * 0.25, pos - dir * s * 0.6 - side * s * 0.75])
		draw_colored_polygon(pts, c)
		draw_polyline(pts + PackedVector2Array([pts[0]]), outline, 2.0)


## Projeté à l'écran, devant la caméra, loin des bords ?
func _on_screen(cam: Camera3D, p: Vector3, visible_rect: Rect2) -> bool:
	return not cam.is_position_behind(p) and visible_rect.has_point(cam.unproject_position(p))


## La ligne de vue de la caméra à `p` passe-t-elle dans la lune (sphère de rayon `r`) ?
func _behind_moon(from: Vector3, p: Vector3, center: Vector3, r: float) -> bool:
	var seg := p - from
	var len2 := seg.length_squared()
	if len2 < 0.0001:
		return false
	var t := clampf((center - from).dot(seg) / len2, 0.0, 1.0)
	return center.distance_to(from + seg * t) < r


func _color_of(e: Node) -> Color:
	if e is EnemyStructure:
		return e.color
	if "data" in e and e.data:
		return e.data.color
	return Color(1.0, 0.3, 0.25)
