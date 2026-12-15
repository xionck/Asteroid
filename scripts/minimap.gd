extends Control
## Mini-carte (HUD, en bas à droite) : la lune en petit globe qui tourne avec le
## robot, pour savoir où sont les ennemis autour de soi.
##
## Le globe est vu de dessus, un peu devant le robot (`tilt_deg`) : le robot est
## sous le centre, son avant vers le haut ; le cône clair montre ce que voit la
## caméra. Dessus, à leur vraie place sur la lune :
##   - ennemis : points de la couleur de leur type ;
##   - structures ennemies : losanges de leur couleur ;
##   - objectifs de la base : carrés blancs, rouges quand ils sont attaqués,
##     gris une fois détruits.
## La grille (méridiens, parallèles) est fixée à la lune : elle défile quand on
## avance ou qu'on tourne. Ce qui est sur la face cachée ne s'affiche pas, et
## s'estompe en passant le bord du globe (rien n'apparaît d'un coup).
## Remplace les repères au bord de l'écran (essayés le 15/12/2026, pas retenus).

@export var radius := 100.0               ## rayon du globe à l'écran (px)
@export var margin := Vector2(24, 24)     ## distance au coin bas droit (px)
## Inclinaison : on voit le globe un peu de devant le robot, qui est donc sous
## le centre ; ce qui est devant lui est au milieu du globe, le plus lisible.
@export_range(0.0, 60.0) var tilt_deg := 20.0
@export var grid_step_deg := 30.0         ## écart des méridiens et parallèles
@export var dot_radius := 3.5             ## point d'un ennemi (px)
@export var structure_size := 6.5         ## losange d'une structure (px)
@export var objective_size := 4.5         ## demi-côté du carré d'un objectif (px)
@export var player_size := 9.0            ## flèche du robot (px)
@export var fov_length := 0.42            ## longueur du cône de vue (× rayon du globe)
## Profondeur (0 = bord du globe, 1 = face à nous) sur laquelle un point s'estompe
## en passant derrière le globe.
@export var rim_fade := 0.15

@export_group("Groupes")
## Les points d'ennemis s'agglomèrent : un ennemi rejoint un paquet quand il est à
## moins de ça (m) de son centre…
@export var join_radius := 6.0
## … et ne le quitte que s'il s'éloigne à plus de ça (m) du centre des autres :
## l'écart évite qu'un ennemi qui bouge un peu entre et sorte sans arrêt.
@export var leave_radius := 12.0
## Point d'un paquet : rayon × √(nombre d'ennemis), jusqu'à × ça.
@export var group_max_scale := 3.0

@export_group("Danger")
## Un ennemi à moins de ça (m) du robot : cercle rouge autour de sa flèche…
@export var danger_radius := 12.0
## … qui ne s'éteint qu'une fois le plus proche à plus de danger_radius + ça (m) :
## il ne clignote pas quand un ennemi tourne autour de la limite.
@export var danger_margin := 3.0

@export_group("Couleurs")
@export var globe_color := Color(0.15, 0.16, 0.2, 0.88)
@export var rim_color := Color(0.75, 0.79, 0.88, 0.75)
@export var grid_color := Color(0.72, 0.78, 0.9, 0.16)
@export var view_color := Color(1.0, 1.0, 1.0, 0.13)
@export var player_color := Color(1.0, 0.97, 0.8)
@export var objective_color := Color(1.0, 1.0, 1.0)
@export var alert_color := Color(1.0, 0.25, 0.15)
@export var destroyed_color := Color(0.45, 0.45, 0.45)
@export var danger_color := Color(1.0, 0.15, 0.1)

var _player: Node3D = null
var _points := []        # points du frame (voir points())
var _view := {}          # repère de la vue du frame (voir _frame())
var _groups := []        # paquets d'ennemis, d'un frame à l'autre : listes d'ennemis
var _danger := false     # ennemi près du robot (cercle rouge)
var _time := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_player = owner as Node3D


func _process(delta: float) -> void:
	_time += delta
	_view = _frame()
	_points = _compute()
	_update_danger()
	queue_redraw()


## Centre du globe à l'écran (px).
func globe_center() -> Vector2:
	return get_viewport_rect().size - margin - Vector2(radius, radius)


## Ce qui est dessiné sur le globe ce frame. Chaque point : `kind` ("joueur",
## "ennemi", "structure" ou "objectif"), `node`, `pos` (px, à l'écran), `depth`
## (1 = face à nous, 0 = bord du globe, < 0 = face cachée), `alpha`, `color`.
## Un point d'ennemi peut être un paquet : `nodes` (ses ennemis), `count`.
## Les points de la face cachée n'y sont pas.
func points() -> Array:
	return _points


## Repère de la vue : `center` et `radius` de la lune, `right` et `up_s`
## (droite et haut de l'écran), `view` (vers l'observateur). Vide sans caméra.
func _frame() -> Dictionary:
	var cam := get_viewport().get_camera_3d()
	var planet := get_tree().get_first_node_in_group("planets") as Node3D
	if cam == null or planet == null or _player == null:
		return {}
	var center := planet.global_position
	var up := (_player.global_position - center).normalized()
	# Avant de la caméra, à plat sur la lune : le haut de la mini-carte.
	var fwd := -cam.global_basis.z
	fwd -= up * fwd.dot(up)
	if fwd.length_squared() < 0.0001:
		fwd = -_player.global_basis.z
		fwd -= up * fwd.dot(up)
	fwd = fwd.normalized()
	var t := deg_to_rad(tilt_deg)
	var rect := get_viewport_rect()
	return {
		"center": center, "basis": planet.global_basis.orthonormalized(),
		"moon_r": (_player.global_position - center).length(),
		"right": fwd.cross(up), "up_s": fwd * cos(t) - up * sin(t), "view": up * cos(t) + fwd * sin(t),
		# Demi-champ horizontal de la caméra, pour le cône de vue.
		"half_fov": atan(tan(deg_to_rad(cam.fov) * 0.5) * rect.size.x / maxf(rect.size.y, 1.0)),
	}


## Position à l'écran (x, y en px) et profondeur (z) d'une direction depuis le
## centre de la lune (projection orthographique du globe).
func _project_dir(d: Vector3) -> Vector3:
	var c := globe_center()
	return Vector3(c.x + d.dot(_view.right) * radius, c.y - d.dot(_view.up_s) * radius, d.dot(_view.view))


func _project(world: Vector3) -> Vector3:
	return _project_dir((world - (_view.center as Vector3)).normalized())


func _compute() -> Array:
	if _view.is_empty():
		return []
	var out := []
	var tree := get_tree()
	for o in tree.get_nodes_in_group("objectives"):
		var obj := o as Objective
		if obj == null or not obj.is_inside_tree():
			continue
		var col := objective_color
		if obj.is_destroyed():
			col = destroyed_color
		elif obj.alert_left > 0.0:
			col = alert_color
		_add(out, "objectif", obj, col)
	for s in tree.get_nodes_in_group("enemy_structures"):
		if _alive(s):
			_add(out, "structure", s, s.color)
	var alive := tree.get_nodes_in_group("enemies").filter(func(e): return _alive(e))
	_update_groups(alive)
	for g in _groups:
		_add_group(out, g)
	_add(out, "joueur", _player, player_color)
	return out


func _add(out: Array, kind: String, n: Node3D, color: Color) -> void:
	var p := _project(n.global_position)
	if p.z <= 0.0:
		return  # face cachée
	out.append({"kind": kind, "node": n, "pos": Vector2(p.x, p.y), "depth": p.z,
			"alpha": clampf(p.z / maxf(rim_fade, 0.001), 0.0, 1.0), "color": color})


## Point d'un paquet d'ennemis (ou d'un seul) : à son centre, de la couleur du
## type le plus nombreux (à égalité, celle du premier venu).
func _add_group(out: Array, g: Array) -> void:
	var p := _project(_centroid(g))
	if p.z <= 0.0:
		return  # face cachée
	var votes := {}
	for e in g:
		var c := _color_of(e)
		votes[c] = votes.get(c, 0) + 1
	var color := _color_of(g[0])
	for e in g:
		if votes[_color_of(e)] > votes[color]:
			color = _color_of(e)
	out.append({"kind": "ennemi", "node": g[0], "nodes": g.duplicate(), "count": g.size(),
			"pos": Vector2(p.x, p.y), "depth": p.z,
			"alpha": clampf(p.z / maxf(rim_fade, 0.001), 0.0, 1.0), "color": color})


## Paquets d'ennemis d'un frame à l'autre (avec les ennemis vivants `alive`) :
## 1) on retire ceux qui ne sont plus là ;
## 2) un membre à plus de `leave_radius` m du centre des autres sort ;
## 3) un ennemi seul rejoint le paquet dont le centre est à `join_radius` m,
##    sinon il forme le sien (d'un) ;
## 4) deux paquets dont les centres sont à `join_radius` m fusionnent.
func _update_groups(alive: Array) -> void:
	var here := {}
	for e in alive:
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
			leaving.pop_front()  # tous s'écartent : le premier garde le paquet
		for e in leaving:
			g.erase(e)
			loose.append(e)
	var placed := {}
	for g in groups:
		for e in g:
			placed[e] = true
	for e in alive:
		if not placed.has(e) and not loose.has(e):
			loose.append(e)  # nouvel ennemi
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


## Ennemi près du robot ? Allumé à `danger_radius` m, éteint au-delà de
## `danger_radius + danger_margin` m.
func danger() -> bool:
	return _danger


func _update_danger() -> void:
	if _player == null:
		return
	var nearest := INF
	for e in get_tree().get_nodes_in_group("enemies"):
		if _alive(e):
			nearest = minf(nearest, _player.global_position.distance_to((e as Node3D).global_position))
	_danger = nearest <= (danger_radius + danger_margin if _danger else danger_radius)


func _alive(n: Node) -> bool:
	var e := n as Node3D
	if e == null or not e.is_inside_tree() or e.is_queued_for_deletion():
		return false
	var h := e.get_node_or_null("Health") as Health
	return h == null or not h.is_dead()


func _color_of(e: Node) -> Color:
	if "data" in e and e.data:
		return e.data.color
	return Color(1.0, 0.3, 0.25)


func _draw() -> void:
	if _view.is_empty() or get_viewport_rect().size.y < 4.0 * radius:
		return  # pas de caméra, ou fenêtre minuscule (tests sans écran)
	var c := globe_center()
	# Globe : ombre, fond, reflet vers le haut à gauche (fausse sphère), bord.
	draw_circle(c + Vector2(2, 3), radius + 2.0, Color(0, 0, 0, 0.35))
	draw_circle(c, radius, globe_color)
	for i in 14:
		var k := 1.0 - (i + 1) / 15.0
		draw_circle(c + Vector2(-0.3, -0.35) * radius * (1.0 - k), radius * k, Color(1, 1, 1, 0.014))
	_draw_grid()
	draw_arc(c, radius, 0.0, TAU, 72, rim_color, 1.5, true)
	# Cône de vue du robot.
	var me := _project(_player.global_position)
	var mp := Vector2(me.x, me.y)
	var l := fov_length * radius
	var hf: float = _view.half_fov
	draw_colored_polygon(PackedVector2Array([mp, mp + Vector2(sin(-hf), -cos(hf)) * l,
			mp + Vector2(0, -l * 1.05), mp + Vector2(sin(hf), -cos(hf)) * l]), view_color)
	# Objectifs, structures, cercle de danger (sous les ennemis, qu'on voie ceux qui
	# sont tout près), ennemis, puis le robot par-dessus.
	for kind in ["objectif", "structure", "ennemi", "joueur"]:
		if kind == "ennemi" and _danger:
			_draw_danger(mp)
		for p in _points:
			if p.kind == kind:
				_draw_point(p)


## Cercle rouge qui pulse autour de la flèche du robot : il entoure la zone de
## `danger_radius` m (à l'échelle du globe), au moins la flèche.
func _draw_danger(at: Vector2) -> void:
	var r := danger_ring_radius()
	var pulse := 0.5 + 0.5 * sin(_time * TAU * 2.0)
	var fill := danger_color
	fill.a = 0.12 + 0.1 * pulse
	draw_circle(at, r, fill)
	var ring := danger_color
	ring.a = 0.65 + 0.35 * pulse
	draw_arc(at, r, 0.0, TAU, 40, Color(0, 0, 0, 0.6), 4.0, true)
	draw_arc(at, r, 0.0, TAU, 40, ring, 2.5, true)


## Rayon (px) du cercle de danger : `danger_radius` m à l'échelle du globe.
func danger_ring_radius() -> float:
	var moon_r: float = _view.get("moon_r", 80.0)
	return maxf(radius * sin(minf(danger_radius / maxf(moon_r, 1.0), PI * 0.5)), player_size + 5.0)


func _draw_point(p: Dictionary) -> void:
	var pos: Vector2 = p.pos
	var col: Color = p.color
	col.a *= p.alpha
	var outline := Color(0, 0, 0, 0.85 * p.alpha)
	match p.kind:
		"ennemi":
			# Un paquet : point plus gros (surface ∝ nombre d'ennemis), avec leur nombre.
			var n: int = p.get("count", 1)
			var r := dot_radius * minf(sqrt(n), group_max_scale)
			draw_circle(pos, r + 1.2, outline)
			draw_circle(pos, r, col)
			if n >= 3:
				var font := get_theme_default_font()
				var label := str(n)
				var fs := 10
				var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				var lp := pos + Vector2(-w * 0.5, fs * 0.35)
				draw_string_outline(font, lp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, outline)
				draw_string(font, lp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, p.alpha))
		"structure":
			var s := structure_size
			var pts := PackedVector2Array([pos + Vector2(0, -s), pos + Vector2(s * 0.75, 0),
					pos + Vector2(0, s), pos + Vector2(-s * 0.75, 0)])
			draw_colored_polygon(pts, col)
			draw_polyline(pts + PackedVector2Array([pts[0]]), outline, 1.5, true)
		"objectif":
			var r := Rect2(pos - Vector2.ONE * objective_size, Vector2.ONE * objective_size * 2.0)
			draw_rect(r, col)
			draw_rect(r, outline, false, 1.2)
		"joueur":
			var s := player_size
			var pts := PackedVector2Array([pos + Vector2(0, -s), pos + Vector2(s * 0.7, s * 0.7),
					pos + Vector2(0, s * 0.3), pos + Vector2(-s * 0.7, s * 0.7)])
			draw_colored_polygon(pts, col)
			draw_polyline(pts + PackedVector2Array([pts[0]]), outline, 2.0, true)


## Méridiens et parallèles de la lune, seulement sur la face visible.
func _draw_grid() -> void:
	var b: Basis = _view.basis
	var step := deg_to_rad(grid_step_deg)
	var lon := 0.0
	while lon < PI - 0.001:
		var a := b.y
		var bb := b.x * cos(lon) + b.z * sin(lon)
		_draw_circle_on_globe(func(t): return a * cos(t) + bb * sin(t))
		lon += step
	var lat := -PI * 0.5 + step
	while lat < PI * 0.5 - 0.001:
		var y := b.y * sin(lat)
		var r := cos(lat)
		_draw_circle_on_globe(func(t): return y + (b.x * cos(t) + b.z * sin(t)) * r)
		lat += step


func _draw_circle_on_globe(point_at: Callable, samples := 64) -> void:
	var prev := Vector3.ZERO
	for i in samples + 1:
		var q := _project_dir(point_at.call(TAU * i / samples))
		if i > 0 and q.z > 0.0 and prev.z > 0.0:
			var col := grid_color
			col.a *= clampf(minf(q.z, prev.z) / 0.3, 0.0, 1.0)  # s'estompe vers le bord
			draw_line(Vector2(prev.x, prev.y), Vector2(q.x, q.y), col, 1.0, true)
		prev = q
