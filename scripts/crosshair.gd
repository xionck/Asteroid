extends Control
## Viseur à l'écran : un cercle et 4 traits, dessinés à l'endroit où la balle
## va toucher (le joueur calcule ce point et appelle `show_at`).
## Il devient rouge quand la balle va toucher un ennemi.

@export var radius := 10.0          ## rayon du cercle (pixels)
@export var gap := 4.0              ## espace entre le cercle et les traits
@export var tick := 7.0             ## longueur des traits
@export var thickness := 2.0
@export var color := Color(1, 1, 1, 0.85)
@export var target_color := Color(1, 0.25, 0.2, 0.95)  ## couleur sur un ennemi

var _on_target := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Place le viseur au point `screen_pos` (pixels). `on_target` = vise un ennemi.
func show_at(screen_pos: Vector2, on_target: bool) -> void:
	visible = true
	position = screen_pos
	if on_target != _on_target:
		_on_target = on_target
		queue_redraw()


func _draw() -> void:
	var c := target_color if _on_target else color
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 32, c, thickness, true)
	for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		draw_line(d * (radius + gap), d * (radius + gap + tick), c, thickness, true)
	draw_circle(Vector2.ZERO, 1.5, c)
