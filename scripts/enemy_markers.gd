extends Control
## Repères des ennemis (HUD) : où sont les ennemis qu'on ne voit pas.
##
## Pour chaque ennemi (groupe `enemies`) ou structure ennemie (`enemy_structures`)
## qu'on ne voit pas, un repère de la couleur de son type, avec sa distance :
##   - devant, mais caché derrière la crête (courbure de la lune) : une flèche
##     pointée vers le bas, posée sur l'horizon, là où il se trouve (« derrière
##     cette crête ») ;
##   - hors de l'écran : une flèche au bord, pointée vers lui. Sur les côtés =
##     à gauche / à droite ; plus il est derrière, plus elle descend ; en bas au
##     milieu = juste derrière le robot. Jamais en haut de l'écran.
## Structure : un losange plus gros (c'est elle qu'il faut détruire). Plus il est
## proche, plus le repère est grand et opaque. Au-delà de `max_distance` m, rien.
## Un ennemi visible à l'écran n'a pas de repère.

@export var max_distance := 120.0      ## au-delà, pas de repère (m)
@export var near_distance := 15.0      ## à cette distance ou moins : taille et opacité pleines (m)
## Distance (px) des repères hors écran aux bords gauche / droit et bas.
@export var edge_margin := Vector2(60, 55)
@export var arrow_size := 20.0         ## taille d'une flèche proche (px)
@export var structure_size := 26.0     ## taille d'un losange de structure proche (px)
@export var min_scale := 0.6           ## taille d'un repère au loin (× la taille proche)
@export var min_alpha := 0.5           ## opacité d'un repère au loin
@export var font_size := 14            ## distance affichée à côté du repère
## Marge (px) : un ennemi projeté si près du bord compte comme hors écran.
@export var screen_margin := 30.0
## Hauteur minimale (px depuis le haut) d'un repère posé sur l'horizon : sous le
## titre de la vague.
@export var pin_min_y := 80.0

var _player: Node3D = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_player = owner as Node3D


func _process(_delta: float) -> void:
	queue_redraw()


## Repères à dessiner. Chacun : `node`, `pos` (pointe de la flèche, px), `dir`
## (sens de la flèche), `color`, `structure`, `near` (proximité 0..1),
## `distance` (m), `horizon` (true = devant, caché par la crête ; false = au bord).
func markers() -> Array:
	var out := []
	var cam := get_viewport().get_camera_3d()
	if cam == null or _player == null:
		return out
	var planet := get_tree().get_first_node_in_group("planets") as Node3D
	if planet == null:
		return out
	var rect := get_viewport_rect()
	if rect.size.x < 4.0 * edge_margin.x or rect.size.y < 4.0 * edge_margin.y:
		return out  # fenêtre minuscule (tests sans écran)
	var center := rect.size * 0.5
	var radii := center - edge_margin
	var visible_rect := rect.grow(-screen_margin)
	var up: Vector3 = (_player.global_position - planet.global_position).normalized()
	# Avant et droite de la caméra, à plat sur la lune : la boussole des repères.
	var fwd := -cam.global_basis.z
	fwd = fwd - up * fwd.dot(up)
	if fwd.length_squared() < 0.0001:
		fwd = -_player.global_basis.z
	fwd = fwd.normalized()
	var right := fwd.cross(up)
	# Demi-champ horizontal de la caméra : en deçà, l'ennemi est « devant ».
	var half_fov := atan(tan(deg_to_rad(cam.fov) * 0.5) * rect.size.x / rect.size.y)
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
		var m := {
			"node": e, "color": _color_of(e), "structure": e is EnemyStructure, "distance": d,
			"near": 1.0 - clampf((d - near_distance) / maxf(max_distance - near_distance, 0.01), 0.0, 1.0),
		}
		var q := cam.unproject_position(p)
		if not cam.is_position_behind(p) and q.x >= screen_margin and q.x <= rect.size.x - screen_margin:
			# Devant, caché par la crête : flèche vers le bas, là où il est.
			m["horizon"] = true
			m["dir"] = Vector2.DOWN
			m["pos"] = Vector2(q.x, clampf(q.y, pin_min_y, rect.size.y - edge_margin.y))
		else:
			# Hors de l'écran : au bord, sur un demi-ovale (côtés puis bas) selon
			# l'angle avec l'avant (demi-champ → au milieu du côté, 180° → en bas).
			var flat := e.global_position - _player.global_position
			flat -= up * flat.dot(up)
			var bearing := atan2(flat.dot(right), flat.dot(fwd))  # 0 devant, + à droite
			var phi := remap(clampf(absf(bearing), half_fov, PI), half_fov, PI, 0.0, PI * 0.5)
			var s := 1.0 if bearing >= 0.0 else -1.0
			var pos := center + Vector2(s * radii.x * cos(phi), radii.y * sin(phi))
			m["horizon"] = false
			m["dir"] = (pos - center).normalized()
			m["pos"] = pos
		out.append(m)
	return out


func _draw() -> void:
	var font := get_theme_default_font()
	for m in markers():
		var tip: Vector2 = m["pos"]
		var dir: Vector2 = m["dir"]
		var near: float = m["near"]
		var scale := lerpf(min_scale, 1.0, near)
		var c: Color = m["color"]
		c.a = lerpf(min_alpha, 0.95, near)
		var outline := Color(0, 0, 0, c.a)
		var side := Vector2(-dir.y, dir.x)
		var s: float = (structure_size if m["structure"] else arrow_size) * scale
		var pts: PackedVector2Array
		if m["structure"]:
			pts = PackedVector2Array([tip, tip - dir * s * 0.85 + side * s * 0.6,
					tip - dir * s * 1.7, tip - dir * s * 0.85 - side * s * 0.6])
		else:
			# Fléchette effilée, encoche profonde : on lit son sens même en biais.
			pts = PackedVector2Array([tip, tip - dir * s * 1.8 + side * s * 0.6,
					tip - dir * s * 1.1, tip - dir * s * 1.8 - side * s * 0.6])
		draw_colored_polygon(pts, c)
		draw_polyline(pts + PackedVector2Array([pts[0]]), outline, 2.0)
		# Distance, derrière la flèche (côté centre de l'écran).
		var label := "%d m" % roundi(m["distance"])
		var lp := tip - dir * (s * 1.8 + font_size * 0.9)
		var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		lp += Vector2(-tw * 0.5, font_size * 0.35)
		var tc := Color(1, 1, 1, c.a)
		draw_string_outline(font, lp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 4, outline)
		draw_string(font, lp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, tc)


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
