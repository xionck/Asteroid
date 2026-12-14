extends Control
## HUD des objectifs (docs/conception.md §2) :
##   - en haut à droite, le nom et les PV de chaque objectif (rouge s'il vient
##     d'être touché, barré une fois détruit) ;
##   - une flèche rouge au bord de l'écran vers un objectif attaqué hors champ.

@export var bar_size := Vector2(180, 10)
@export var margin := Vector2(24, 24)
@export var line_height := 34.0
@export var font_size := 18
@export var hp_color := Color(0.3, 0.85, 1.0)
@export var alert_color := Color(1.0, 0.25, 0.15)
@export var back_color := Color(0, 0, 0, 0.55)
@export var dead_color := Color(0.45, 0.45, 0.45)
## Distance au bord de l'écran des flèches d'alerte (px).
@export var arrow_margin := 56.0
@export var arrow_size := 22.0

var _objectives: Array[Objective] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for o in get_tree().get_nodes_in_group("objectives"):
		_objectives.append(o as Objective)
	visible = not _objectives.is_empty()


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	var y := margin.y
	var x := get_viewport_rect().size.x - margin.x - bar_size.x
	for o in _objectives:
		if not is_instance_valid(o):
			continue
		var h := o.health
		var ratio := h.hp / maxf(h.max_hp, 0.01) if h else 0.0
		var dead := o.is_destroyed()
		var alert := o.alert_left > 0.0 and not dead
		var col := dead_color if dead else (alert_color if alert else Color.WHITE)
		var label := "%s — détruit" % o.display_name if dead else o.display_name
		var pos := Vector2(x, y + font_size)
		draw_string_outline(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 4, Color.BLACK)
		draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)
		var bar := Rect2(Vector2(x, y + font_size + 5), bar_size)
		draw_rect(bar.grow(1.0), back_color)
		if not dead:
			var fill := Rect2(bar.position, Vector2(bar_size.x * ratio, bar_size.y))
			# Clignote quand il est attaqué.
			var blink := alert and int(Time.get_ticks_msec() / 150) % 2 == 0
			draw_rect(fill, alert_color if blink else hp_color)
		y += line_height
	_draw_alert_arrows()


## Flèche au bord de l'écran vers chaque objectif attaqué hors champ.
func _draw_alert_arrows() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var rect := get_viewport_rect()
	var inner := rect.grow(-arrow_margin)
	if inner.size.x <= 0.0 or inner.size.y <= 0.0:
		return  # fenêtre minuscule (tests sans écran)
	var center := rect.size * 0.5
	for o in _objectives:
		if not is_instance_valid(o) or o.alert_left <= 0.0 or o.is_destroyed():
			continue
		var p := o.global_position + o.global_basis.y * o.height * 0.5
		var behind := cam.is_position_behind(p)
		var screen := cam.unproject_position(p)
		if not behind and inner.has_point(screen):
			continue  # visible à l'écran : pas besoin de flèche
		var dir := screen - center
		if behind:
			dir = -dir
		if dir.length_squared() < 1.0:
			dir = Vector2.DOWN
		dir = dir.normalized()
		# Point du bord de l'écran (moins la marge) dans cette direction.
		var half := center - Vector2(arrow_margin, arrow_margin)
		var k := minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
		var tip := center + dir * k
		var side := Vector2(-dir.y, dir.x)
		var pts := PackedVector2Array([tip + dir * arrow_size,
				tip - dir * arrow_size * 0.6 + side * arrow_size * 0.8,
				tip - dir * arrow_size * 0.6 - side * arrow_size * 0.8])
		draw_colored_polygon(pts, alert_color)
		draw_polyline(pts + PackedVector2Array([pts[0]]), Color.BLACK, 2.0)
		var font := get_theme_default_font()
		var lp := tip - dir * arrow_size * 2.0 - Vector2(40, -6)
		draw_string_outline(font, lp, o.display_name, HORIZONTAL_ALIGNMENT_CENTER, 80, 16, 4, Color.BLACK)
		draw_string(font, lp, o.display_name, HORIZONTAL_ALIGNMENT_CENTER, 80, 16, alert_color)
