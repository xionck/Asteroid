extends Control
## Barre d'énergie du sprint, en bas à gauche de l'écran (au centre, elle
## cacherait le robot). Le joueur appelle
## `show_energy` à chaque frame et `refuse` quand un sprint est refusé faute
## d'énergie (la barre clignote en rouge).
## Un trait marque le seuil d'un sprint : au-dessus, la barre est pleine
## couleur (un sprint est possible) ; en dessous, elle est éteinte.

@export var bar_size := Vector2(240, 10)    ## taille de la barre (pixels)
@export var margin := Vector2(40, 40)       ## distance au bord gauche et au bas de l'écran (pixels)
@export var ready_color := Color(0.3, 0.85, 1.0, 0.9)   ## un sprint est possible
@export var empty_color := Color(0.45, 0.55, 0.6, 0.7)  ## pas assez d'énergie
@export var back_color := Color(0, 0, 0, 0.45)
@export var refuse_color := Color(1, 0.25, 0.2, 0.95)
@export var refuse_flash_time := 0.35       ## durée du clignotement (s)

var _energy := 1.0
var _cost := 0.5
var _flash := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_energy(value: float, cost: float) -> void:
	if value != _energy or cost != _cost:
		_energy = value
		_cost = cost
		queue_redraw()


func refuse() -> void:
	_flash = refuse_flash_time
	queue_redraw()


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash = maxf(_flash - delta, 0.0)
		queue_redraw()


func _draw() -> void:
	var screen := get_viewport_rect().size
	var pos := Vector2(margin.x, screen.y - margin.y - bar_size.y) - position
	draw_rect(Rect2(pos - Vector2(2, 2), bar_size + Vector2(4, 4)), back_color)
	var fill := ready_color if _energy >= _cost - 0.0001 else empty_color
	if _flash > 0.0:
		fill = refuse_color
	draw_rect(Rect2(pos, Vector2(bar_size.x * clampf(_energy, 0.0, 1.0), bar_size.y)), fill)
	# Seuil d'un sprint.
	var x := pos.x + bar_size.x * _cost
	draw_line(Vector2(x, pos.y - 3), Vector2(x, pos.y + bar_size.y + 3), Color(1, 1, 1, 0.8), 2.0)
