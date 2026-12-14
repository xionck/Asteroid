extends Label
## Affichage des vagues en haut de l'écran : « Vague 2 / 3 — 5 ennemis »,
## le compte à rebours du répit, puis la fin des vagues.

@export var manager: WaveManager

var _text_wave := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if manager == null:
		manager = get_tree().get_first_node_in_group("wave_manager") as WaveManager
	if manager == null:
		visible = false
		return
	manager.wave_started.connect(func(i, n): _text_wave = "Vague %d / %d" % [i + 1, n])
	manager.all_waves_cleared.connect(func(): _text_wave = "")


func _process(_delta: float) -> void:
	if manager == null:
		return
	if manager.finished:
		text = "Toutes les vagues sont repoussées !"
	elif manager._waiting:
		var next := manager.current + 2
		text = "Vague %d / %d dans %d s" % [next, manager.waves.size(), ceili(maxf(manager.break_left, 0.0))]
	elif _text_wave != "":
		var left := manager.enemies_left()
		text = "%s — %d ennemi%s" % [_text_wave, left, "s" if left > 1 else ""]
	else:
		text = ""
