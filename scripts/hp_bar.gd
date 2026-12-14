extends Control
## Barre de vie du robot, en bas à gauche, au-dessus de la barre d'énergie.
## Lit le nœud Health du joueur (le parent du HUD) ; clignote en rouge quand
## le robot est touché.

@export var bar_size := Vector2(240, 14)    ## taille de la barre (pixels)
@export var margin := Vector2(40, 62)       ## distance au bord gauche et au bas de l'écran (pixels)
@export var hp_color := Color(0.45, 1.0, 0.45, 0.95)
@export var low_color := Color(1.0, 0.75, 0.2, 0.95)  ## sous low_ratio
@export var low_ratio := 0.3
@export var back_color := Color(0, 0, 0, 0.45)
@export var hit_color := Color(1, 0.25, 0.2, 0.95)
@export var hit_flash_time := 0.2

var _health: Health = null
var _flash := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# HUD (CanvasLayer) → Player
	var owner_body := get_parent().get_parent()
	_health = owner_body.get_node_or_null("Health") as Health
	if _health:
		_health.damaged.connect(func(_a, _s): _flash = hit_flash_time)
		_health.hp_changed.connect(func(_h, _m): queue_redraw())


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash = maxf(_flash - delta, 0.0)
		queue_redraw()


func _draw() -> void:
	if _health == null:
		return
	var ratio := clampf(_health.hp / maxf(_health.max_hp, 0.01), 0.0, 1.0)
	var screen := get_viewport_rect().size
	var pos := Vector2(margin.x, screen.y - margin.y - bar_size.y) - position
	draw_rect(Rect2(pos - Vector2(2, 2), bar_size + Vector2(4, 4)), back_color)
	var fill := hit_color if _flash > 0.0 else (low_color if ratio <= low_ratio else hp_color)
	draw_rect(Rect2(pos, Vector2(bar_size.x * ratio, bar_size.y)), fill)
	var font := get_theme_default_font()
	var text := "%d PV" % ceili(_health.hp)
	var tp := pos + Vector2(bar_size.x + 10, bar_size.y)
	draw_string_outline(font, tp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, Color.BLACK)
	draw_string(font, tp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
