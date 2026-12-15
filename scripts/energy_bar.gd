extends Control
## Barre de la jauge d'énergie commune (sprint et pouvoirs), en bas à gauche de
## l'écran (au centre, elle cacherait le robot). Elle lit elle-même la jauge
## (`Energie`) et les pouvoirs (`Pouvoirs`) du joueur qui la porte.
## Un trait par pouvoir équipé marque son coût ; sous la barre, une ligne rappelle les
## touches : allumée si le pouvoir est disponible, éteinte sinon, surlignée
## pendant qu'il agit. Le joueur appelle `refuse` quand un pouvoir est refusé
## faute d'énergie : la barre clignote en rouge.

@export var bar_size := Vector2(240, 10)    ## taille de la barre (pixels)
@export var margin := Vector2(40, 40)       ## distance au bord gauche et au bas de l'écran (pixels)
@export var ready_color := Color(0.3, 0.85, 1.0, 0.9)   ## assez d'énergie pour un sprint
@export var empty_color := Color(0.45, 0.55, 0.6, 0.7)  ## pas assez d'énergie
@export var back_color := Color(0, 0, 0, 0.45)
@export var refuse_color := Color(1, 0.25, 0.2, 0.95)
@export var active_color := Color(1.0, 0.8, 0.3, 1.0)   ## pouvoir en cours
@export var refuse_flash_time := 0.35       ## durée du clignotement (s)
@export var label_size := 13                ## taille du texte des touches

var _flash := 0.0
var _player: Node = null
var _state := []  # dernier état dessiné (pour ne redessiner qu'en cas de changement)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player = owner


func refuse() -> void:
	_flash = refuse_flash_time
	queue_redraw()


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash = maxf(_flash - delta, 0.0)
		queue_redraw()
	var s := [_energy()]
	for m in _markers():
		s.append(m)
	if s != _state:
		_state = s
		queue_redraw()


func _energy() -> float:
	var e := _player.get_node_or_null("Energie") if _player else null
	return e.value if e else 1.0


## [touche, nom, coût, actif] du sprint puis de chaque pouvoir.
func _markers() -> Array:
	var out := []
	if _player == null:
		return out
	var powers := _player.get_node_or_null("Pouvoirs")
	if "sprint_energy_cost" in _player:
		var impact := powers.get_node_or_null("SprintOffensif") if powers else null
		var sprint_name := "Sprint offensif" if impact and impact.enabled else "Sprint"
		out.append(["Maj", sprint_name, _player.sprint_energy_cost, _player.is_sprinting()])
	if powers:
		for a in powers.get_children():
			if a is Ability and a.enabled:
				out.append([a.key_label, a.display_name, a.energy_cost, a.is_active()])
	return out


func _draw() -> void:
	var screen := get_viewport_rect().size
	var energy := _energy()
	var markers := _markers()
	var pos := Vector2(margin.x, screen.y - margin.y - bar_size.y) - position
	draw_rect(Rect2(pos - Vector2(2, 2), bar_size + Vector2(4, 4)), back_color)
	var sprint_cost: float = markers[0][2] if not markers.is_empty() else 0.5
	var fill := ready_color if energy >= sprint_cost - 0.0001 else empty_color
	if _flash > 0.0:
		fill = refuse_color
	draw_rect(Rect2(pos, Vector2(bar_size.x * clampf(energy, 0.0, 1.0), bar_size.y)), fill)
	# Un trait par coût, et la ligne des touches sous la barre.
	var font := get_theme_default_font()
	var x_text := pos.x
	for m in markers:
		var x: float = pos.x + bar_size.x * float(m[2])
		draw_line(Vector2(x, pos.y - 3), Vector2(x, pos.y + bar_size.y + 3), Color(1, 1, 1, 0.8), 2.0)
		var ok: bool = energy >= float(m[2]) - 0.0001
		var col := active_color if m[3] else (Color(1, 1, 1, 0.95) if ok else Color(1, 1, 1, 0.4))
		var text := "[%s] %s %d %%" % [m[0], m[1], roundi(float(m[2]) * 100.0)]
		if font:
			draw_string(font, Vector2(x_text, pos.y + bar_size.y + 6 + label_size), text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, col)
			x_text += font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x + 14
