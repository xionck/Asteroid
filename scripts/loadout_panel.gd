extends Control
## Panneau d'équipement avant la partie (docs/conception.md §4) : le joueur
## choisit UN pouvoir pour toute la partie, parmi le bouclier, la trace
## brûlante et le sprint offensif. Le sprint de base reste toujours disponible.
## Pendant le choix, le jeu est en pause (les vagues n'ont pas commencé).
## Choisir : clic sur une carte, ou touches 1 / 2 / 3 (flèches gauche / droite) ;
## lancer : bouton « Lancer la partie », ou Entrée. Le dernier choix est gardé
## quand on rejoue (la scène est rechargée, pas ce script).

signal chosen(id: String)

## Pouvoirs proposés, dans l'ordre des cartes : nom du nœud dans Player/Pouvoirs.
const CHOICES := ["Bouclier", "TraceBrulante", "SprintOffensif"]

## Dernier pouvoir choisi (gardé d'une partie à l'autre pendant la session).
static var last_choice := "Bouclier"

@export var card_size := Vector2(300, 220)
@export var selected_color := Color(1.0, 0.8, 0.3)
## Capture la souris au lancement (faux pour les captures, dont la fenêtre n'a pas le focus).
@export var capture_mouse := true

var _player: Node = null
var _selected := 0
var _cards: Array[Button] = []
var _launch: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # reste actif pendant la pause
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_player = get_tree().get_first_node_in_group("players")
	_build()
	var i := CHOICES.find(last_choice)
	_select(i if i >= 0 else 0)
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE  # pour cliquer sur les cartes
	_launch.grab_focus()


## Pouvoir actuellement sélectionné (nom du nœud).
func selected_id() -> String:
	return CHOICES[_selected]


## Sélectionne la carte du pouvoir `id`, sans lancer la partie.
func select(id: String) -> void:
	var i := CHOICES.find(id)
	if i >= 0:
		_select(i)


## Choisit `id` et lance la partie.
func choose(id: String) -> void:
	var i := CHOICES.find(id)
	if i >= 0:
		_select(i)
	_start()


func _start() -> void:
	if not visible:
		return
	var id := selected_id()
	last_choice = id
	if _player and _player.has_method("equip"):
		_player.equip(id)
	visible = false
	get_tree().paused = false
	if capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	chosen.emit(id)


func _select(i: int) -> void:
	_selected = clampi(i, 0, CHOICES.size() - 1)
	for k in _cards.size():
		var on := k == _selected
		_cards[k].button_pressed = on
		_cards[k].modulate = Color.WHITE if on else Color(1, 1, 1, 0.6)


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_1, KEY_KP_1:
			_select(0)
		KEY_2, KEY_KP_2:
			_select(1)
		KEY_3, KEY_KP_3:
			_select(2)
		KEY_LEFT:
			_select(_selected - 1)
		KEY_RIGHT:
			_select(_selected + 1)
		KEY_ENTER, KEY_KP_ENTER:
			_start()
		_:
			return
	get_viewport().set_input_as_handled()


func _build() -> void:
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.03, 0.06, 0.82)
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 22)
	center.add_child(box)
	box.add_child(_label("ÉQUIPEMENT", 56, selected_color))
	box.add_child(_label("Choisis un pouvoir pour cette partie. Le sprint (Maj) reste toujours disponible ;\nle sprint et le pouvoir puisent dans la même jauge d'énergie.", 20, Color(0.85, 0.9, 1.0)))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	box.add_child(row)
	var group := ButtonGroup.new()
	for i in CHOICES.size():
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size = card_size
		b.text = "%d — %s" % [i + 1, _card_text(CHOICES[i])]
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.add_theme_font_size_override("font_size", 19)
		b.add_theme_color_override("font_pressed_color", selected_color)
		b.add_theme_color_override("font_hover_pressed_color", selected_color)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_select.bind(i))
		row.add_child(b)
		_cards.append(b)
	_launch = Button.new()
	_launch.text = "Lancer la partie (Entrée)"
	_launch.add_theme_font_size_override("font_size", 26)
	_launch.custom_minimum_size = Vector2(360, 60)
	_launch.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_launch.pressed.connect(_start)
	box.add_child(_launch)
	box.add_child(_label("1, 2, 3 ou clic pour choisir", 16, Color(1, 1, 1, 0.6)))


## Texte d'une carte, avec les valeurs lues sur le pouvoir du joueur.
func _card_text(id: String) -> String:
	var a: Node = _player.get_node_or_null("Pouvoirs/" + id) if _player else null
	match id:
		"Bouclier":
			var cost := roundi(a.energy_cost * 100.0) if a else 40
			var dur: float = a.duration if a else 2.5
			return "BOUCLIER\n[E] · %d %% d'énergie\n\nBulle de %s s : aucun dégât, détruit les tirs ennemis, repousse les ennemis qui la touchent." % [cost, _num(dur)]
		"TraceBrulante":
			var cost := roundi(a.energy_cost * 100.0) if a else 35
			var dur: float = a.duration if a else 3.0
			var dps: float = a.damage_per_second if a else 4.0
			return "TRACE BRÛLANTE\n[F] · %d %% d'énergie\n\nPendant %s s, laisse une traînée de feu : %s PV/s aux ennemis qui marchent dessus." % [cost, _num(dur), _num(dps)]
		"SprintOffensif":
			var dmg: float = a.damage if a else 3.0
			var cost := roundi(_player.sprint_energy_cost * 100.0) if _player and "sprint_energy_cost" in _player else 50
			return "SPRINT OFFENSIF\n[Maj] · le sprint (%d %%)\n\nLe sprint traverse les ennemis : %s dégâts chacun (un Mêlée en meurt) et il les éjecte." % [cost, _num(dmg)]
	return id


func _num(v: float) -> String:
	return str(v).replace(".", ",") if v != roundf(v) else str(int(v))


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	return l
