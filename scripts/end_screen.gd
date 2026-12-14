extends Control
## Écran de fin de partie : « VICTOIRE » ou « DÉFAITE », la raison, et
## « Rejouer » (bouton, ou touche Entrée / R). Écoute le GameState.

@export var victory_color := Color(0.45, 1.0, 0.55)
@export var defeat_color := Color(1.0, 0.3, 0.25)

var _game: GameState = null
var _title: Label
var _reason: Label
var _button: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # reste actif quand le jeu est en pause
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.45)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 18)
	center.add_child(box)
	_title = _make_label(72)
	_reason = _make_label(28)
	box.add_child(_title)
	box.add_child(_reason)
	_button = Button.new()
	_button.text = "Rejouer (Entrée)"
	_button.add_theme_font_size_override("font_size", 26)
	_button.custom_minimum_size = Vector2(280, 56)
	_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_button.pressed.connect(_restart)
	box.add_child(_button)
	_game = get_tree().get_first_node_in_group("game_state") as GameState
	if _game:
		_game.game_over.connect(_on_game_over)


func _make_label(size: int) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 10)
	return l


func _on_game_over(victory: bool, why: String) -> void:
	_title.text = "VICTOIRE" if victory else "DÉFAITE"
	_title.add_theme_color_override("font_color", victory_color if victory else defeat_color)
	_reason.text = why
	visible = true
	# La souris est libre pour cliquer sur « Rejouer ».
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_button.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_R]:
		_restart()


func _restart() -> void:
	if _game:
		_game.restart()
