class_name GameState
extends Node
## État de la partie (docs/conception.md §2 et §8), à un seul endroit :
## victoire quand la dernière vague est repoussée, défaite quand le robot meurt
## ou quand tous les objectifs sont détruits.
## Un nœud de main.tscn (groupe « game_state ») plutôt qu'un autoload : son état
## repart de zéro avec le niveau (« Rejouer » recharge la scène), et les
## scènes de test sans partie n'en ont pas.

## Émis une seule fois, à la fin de la partie.
signal game_over(victory: bool, reason: String)

enum State { EN_COURS, VICTOIRE, DEFAITE }

## Délai (s) entre la fin de la partie et la pause du jeu (on voit la fin).
@export var pause_delay := 2.0
## Met le jeu en pause à la fin (désactivé par les tests et les captures).
@export var pause_on_end := true

var state := State.EN_COURS
var reason := ""

var _pause_left := -1.0


func _ready() -> void:
	add_to_group("game_state")
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Les autres nœuds de Main sont prêts avant nous (enfants plus haut).
	var waves := get_tree().get_first_node_in_group("wave_manager") as WaveManager
	if waves:
		waves.all_waves_cleared.connect(_on_all_waves_cleared)
	for o in get_tree().get_nodes_in_group("objectives"):
		(o as Objective).destroyed.connect(_on_objective_destroyed)
	for p in get_tree().get_nodes_in_group("players"):
		var h := p.get_node_or_null("Health") as Health
		if h:
			h.died.connect(_on_player_died.unbind(1))


func is_over() -> bool:
	return state != State.EN_COURS


func objectives_left() -> int:
	var n := 0
	for o in get_tree().get_nodes_in_group("objectives"):
		if not (o as Objective).is_destroyed():
			n += 1
	return n


func _on_all_waves_cleared() -> void:
	_end(true, "Toutes les vagues sont repoussées !")


func _on_objective_destroyed(_o: Objective) -> void:
	if objectives_left() == 0:
		_end(false, "La base est détruite.")


func _on_player_died() -> void:
	for p in get_tree().get_nodes_in_group("players"):
		var h := p.get_node_or_null("Health") as Health
		if h and not h.is_dead():
			return
	_end(false, "Le robot est détruit.")


func _end(victory: bool, why: String) -> void:
	if is_over():
		return
	state = State.VICTOIRE if victory else State.DEFAITE
	reason = why
	# Plus de nouveaux ennemis.
	var waves := get_tree().get_first_node_in_group("wave_manager") as WaveManager
	if waves:
		waves.set_physics_process(false)
	_pause_left = pause_delay if pause_on_end else -1.0
	game_over.emit(victory, why)


func _process(delta: float) -> void:
	if _pause_left > 0.0:
		_pause_left -= delta
		if _pause_left <= 0.0:
			get_tree().paused = true


## Rejoue la partie depuis le début (bouton de l'écran de fin).
func restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()
