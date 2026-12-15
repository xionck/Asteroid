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
## Ennemis groupés : une seule flèche « ×N », voir markers() ; les repères ne
## changent pas au moindre mouvement (groupes et apparitions avec hystérésis).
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
@export_group("Groupes")
## Un ennemi rejoint un groupe (ou en forme un avec un autre) quand il est à
## moins de ça (m) de son centre : il faut vraiment être ensemble.
@export var join_radius := 6.0
## … et ne le quitte que s'il s'éloigne à plus de ça (m) du centre des autres.
## L'écart entre les deux évite qu'un ennemi qui bouge un peu entre et sorte
## sans arrêt du groupe.
@export var leave_radius := 12.0
## Un ennemi doit être visible (ou caché) depuis au moins ça (s) pour que son
## repère disparaisse (ou apparaisse) : rien ne clignote quand il passe une
## crête ou longe le bord de l'écran.
@export var switch_delay := 0.3
@export var group_growth := 0.12      ## flèche d'un groupe : + ça par ennemi en plus
@export var group_max_growth := 1.5   ## … jusqu'à cette taille (× la flèche seule)

var _player: Node3D = null
var _shown := {}    # ennemi → { "on": repère affiché ?, "t": depuis quand l'inverse est vrai (s) }
var _groups := []   # groupes d'un frame à l'autre : listes d'ennemis
var _markers := []  # repères du frame


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_player = owner as Node3D


func _process(delta: float) -> void:
	_markers = _compute(delta)
	queue_redraw()


## Repères du frame. Chacun : `nodes` (les ennemis qu'il représente), `count`,
## `pos` (pointe de la flèche, px), `dir` (sens de la flèche), `color`,
## `structure`, `distance` (m) et `near` (proximité 0..1) du plus proche,
## `horizon` (true = devant, caché par la crête ; false = au bord).
##
## Groupes : pour ne pas surcharger l'écran, les ennemis vraiment ensemble
## (`join_radius`) n'ont qu'une flèche, vers leur centre : couleur du type le plus
## nombreux, « ×N », distance du plus proche. Les groupes durent d'un frame à
## l'autre et ne changent que sur un vrai changement (un ennemi qui s'éloigne de
## plus de `leave_radius`, qui arrive, qui meurt ou qu'on voit). Les structures
## restent à part.
func markers() -> Array:
	return _markers


func _compute(delta: float) -> Array:
	var ctx := _context()
	if ctx.is_empty():
		_shown.clear()
		_groups.clear()
		return []
	var cam: Camera3D = ctx.cam
	var planet: Node3D = ctx.planet
	var out := []
	var hidden := []
	var seen := {}
	var nodes := get_tree().get_nodes_in_group("enemies") + get_tree().get_nodes_in_group("enemy_structures")
	for n in nodes:
		var e := n as Node3D
		if e == null or not e.is_inside_tree() or e.is_queued_for_deletion():
			continue
		var h := e.get_node_or_null("Health") as Health
		if h and h.is_dead():
			continue
		if _player.global_position.distance_to(e.global_position) > max_distance:
			continue
		seen[e] = true
		var p := e.global_position + e.global_basis.y * 0.8
		var want := not (_on_screen(cam, p, ctx.visible_rect)
				and not _behind_moon(cam.global_position, p, planet.global_position, ctx.ground_r))
		if not _debounced(e, want, delta):
			continue  # on le voit : pas de repère
		if e is EnemyStructure:
			out.append(_build([e], ctx))  # une structure garde toujours son repère
		else:
			hidden.append(e)
	for e in _shown.keys():
		if not seen.has(e):
			_shown.erase(e)
	_update_groups(hidden)
	for g in _groups:
		out.append(_build(g, ctx))
	return out


## Repère affiché pour `e` ? Bascule seulement si `want` reste vrai (ou faux)
## `switch_delay` s. Un ennemi qui vient d'arriver prend tout de suite `want`.
func _debounced(e: Node, want: bool, delta: float) -> bool:
	if not _shown.has(e):
		_shown[e] = {"on": want, "t": 0.0}
		return want
	var s: Dictionary = _shown[e]
	if want == s.on:
		s.t = 0.0
	else:
		s.t += delta
		if s.t >= switch_delay:
			s.on = want
			s.t = 0.0
	return s.on


## Met à jour les groupes d'un frame à l'autre, avec les ennemis à repère :
## 1) on retire ceux qui ne sont plus là (morts, visibles) ;
## 2) un membre à plus de `leave_radius` m du centre des autres sort ;
## 3) un ennemi seul rejoint le groupe dont le centre est à `join_radius` m,
##    sinon il forme son propre groupe (d'un) ;
## 4) deux groupes dont les centres sont à `join_radius` m fusionnent.
func _update_groups(hidden: Array) -> void:
	var here := {}
	for e in hidden:
		here[e] = true
	var groups := []
	for g in _groups:
		var kept: Array = g.filter(func(e): return is_instance_valid(e) and here.has(e))
		if not kept.is_empty():
			groups.append(kept)
	var loose := []
	for g in groups:
		if g.size() < 2:
			continue
		var leaving := []
		for e in g:
			var others := Vector3.ZERO
			for o in g:
				if o != e:
					others += (o as Node3D).global_position
			others /= g.size() - 1
			if (e as Node3D).global_position.distance_to(others) > leave_radius:
				leaving.append(e)
		if leaving.size() == g.size():
			leaving.pop_front()  # tous s'écartent : le premier garde le groupe
		for e in leaving:
			g.erase(e)
			loose.append(e)
	var placed := {}
	for g in groups:
		for e in g:
			placed[e] = true
	for e in hidden:
		if not placed.has(e) and not loose.has(e):
			loose.append(e)  # nouveau repère
	for e in loose:
		var best: Array = []
		var best_d := join_radius
		for g in groups:
			var d := (e as Node3D).global_position.distance_to(_centroid(g))
			if d <= best_d:
				best = g
				best_d = d
		if best.is_empty():
			groups.append([e])
		else:
			best.append(e)
	var merged := true
	while merged:
		merged = false
		for i in groups.size():
			for j in range(i + 1, groups.size()):
				if _centroid(groups[i]).distance_to(_centroid(groups[j])) <= join_radius:
					groups[i].append_array(groups[j])
					groups.remove_at(j)
					merged = true
					break
			if merged:
				break
	_groups = groups


func _centroid(g: Array) -> Vector3:
	var c := Vector3.ZERO
	for e in g:
		c += (e as Node3D).global_position
	return c / g.size()


## Caméra, écran et boussole du frame ; vide si on ne peut rien dessiner.
func _context() -> Dictionary:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _player == null:
		return {}
	var planet := get_tree().get_first_node_in_group("planets") as Node3D
	if planet == null:
		return {}
	var rect := get_viewport_rect()
	if rect.size.x < 4.0 * edge_margin.x or rect.size.y < 4.0 * edge_margin.y:
		return {}  # fenêtre minuscule (tests sans écran)
	var up: Vector3 = (_player.global_position - planet.global_position).normalized()
	# Avant et droite de la caméra, à plat sur la lune : la boussole des repères.
	var fwd := -cam.global_basis.z
	fwd = fwd - up * fwd.dot(up)
	if fwd.length_squared() < 0.0001:
		fwd = -_player.global_basis.z
	fwd = fwd.normalized()
	return {
		"cam": cam, "planet": planet, "rect": rect, "center": rect.size * 0.5,
		"radii": rect.size * 0.5 - edge_margin, "visible_rect": rect.grow(-screen_margin),
		"up": up, "fwd": fwd, "right": fwd.cross(up),
		# Demi-champ horizontal de la caméra : en deçà, l'ennemi est « devant ».
		"half_fov": atan(tan(deg_to_rad(cam.fov) * 0.5) * rect.size.x / rect.size.y),
		"ground_r": _player.global_position.distance_to(planet.global_position) - 1.5,
	}


## Où mettre la flèche d'un ennemi (ou d'un groupe) au point `world` :
## { pos, dir, horizon }.
func _place(world: Vector3, ctx: Dictionary) -> Dictionary:
	var cam: Camera3D = ctx.cam
	var rect: Rect2 = ctx.rect
	var center: Vector2 = ctx.center
	var up_here: Vector3 = (world - (ctx.planet as Node3D).global_position).normalized()
	var p := world + up_here * 0.8
	var q := cam.unproject_position(p)
	if not cam.is_position_behind(p) and q.x >= screen_margin and q.x <= rect.size.x - screen_margin:
		# Devant, caché par la crête : flèche vers le bas, là où il est.
		return {"horizon": true, "dir": Vector2.DOWN,
				"pos": Vector2(q.x, clampf(q.y, pin_min_y, rect.size.y - edge_margin.y))}
	# Hors de l'écran : au bord, sur un demi-ovale (côtés puis bas) selon l'angle
	# avec l'avant (demi-champ → au milieu du côté, 180° → en bas au milieu).
	var up: Vector3 = ctx.up
	var flat := world - _player.global_position
	flat -= up * flat.dot(up)
	var bearing := atan2(flat.dot(ctx.right), flat.dot(ctx.fwd))  # 0 devant, + à droite
	var half_fov: float = ctx.half_fov
	var phi := remap(clampf(absf(bearing), half_fov, PI), half_fov, PI, 0.0, PI * 0.5)
	var s := 1.0 if bearing >= 0.0 else -1.0
	var radii: Vector2 = ctx.radii
	var pos := center + Vector2(s * radii.x * cos(phi), radii.y * sin(phi))
	return {"horizon": false, "dir": (pos - center).normalized(), "pos": pos}


## Le repère d'un ennemi seul ou d'un groupe : flèche vers son centre, couleur
## du type le plus nombreux (à égalité, celle du plus proche), distance et
## proximité du plus proche.
func _build(nodes: Array, ctx: Dictionary) -> Dictionary:
	var from := _player.global_position
	var sorted := nodes.duplicate()
	sorted.sort_custom(func(a, b): return from.distance_to(a.global_position) < from.distance_to(b.global_position))
	var lead: Node3D = sorted[0]
	var centroid := Vector3.ZERO
	var votes := {}
	for e in sorted:
		centroid += (e as Node3D).global_position
		var c := _color_of(e)
		votes[c] = votes.get(c, 0) + 1
	var color := _color_of(lead)
	for e in sorted:
		if votes[_color_of(e)] > votes[color]:
			color = _color_of(e)
	var d := from.distance_to(lead.global_position)
	var m := _place(centroid / sorted.size(), ctx)
	m.merge({"nodes": sorted, "count": sorted.size(), "color": color,
			"structure": lead is EnemyStructure, "distance": d, "near": _nearness(d)})
	return m


func _nearness(d: float) -> float:
	return 1.0 - clampf((d - near_distance) / maxf(max_distance - near_distance, 0.01), 0.0, 1.0)


func _draw() -> void:
	var font := get_theme_default_font()
	for m in _markers:
		var tip: Vector2 = m["pos"]
		var dir: Vector2 = m["dir"]
		var near: float = m["near"]
		var count: int = m["count"]
		# Un groupe : flèche plus grosse (jusqu'à × group_max_growth).
		var scale := lerpf(min_scale, 1.0, near) * minf(1.0 + group_growth * (count - 1), group_max_growth)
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
		# Nombre d'ennemis (groupe) et distance du plus proche, derrière la flèche.
		var label := "%d m" % roundi(m["distance"])
		if count > 1:
			label = "×%d  %s" % [count, label]
		var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		# Centre du texte assez loin pour ne pas mordre sur la queue, même à l'horizontale.
		var back := s * 1.8 + 6.0 + absf(dir.x) * tw * 0.5 + absf(dir.y) * font_size * 0.6
		var lp := tip - dir * back + Vector2(-tw * 0.5, font_size * 0.35)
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
