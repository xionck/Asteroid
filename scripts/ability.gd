class_name Ability
extends Node
## Base des pouvoirs du joueur (docs/conception.md §4). Un nœud par pouvoir,
## enfant du nœud `Pouvoirs` du joueur. Un appui sur `action` l'active s'il y a
## assez d'énergie (jauge commune `Energy` du joueur) : il dure `duration` s.
## Les pouvoirs redéfinissent `_on_activated`, `_active_process` et `_on_ended`.

signal activated(ability: Ability)
signal ended(ability: Ability)

@export var display_name := "Pouvoir"   ## nom affiché (HUD)
@export var action := ""                ## action d'entrée qui l'active (project.godot)
@export var key_label := ""             ## touche affichée dans le HUD
@export_range(0.0, 1.0) var energy_cost := 0.3  ## part de la jauge consommée
@export var duration := 2.0             ## durée d'effet (s)
## Équipé pour cette partie (panneau d'équipement). Désactivé : la touche ne fait rien
## et la barre d'énergie ne l'affiche pas.
@export var enabled := true

var player: Node3D = null
var energy: Energy = null
var _active_left := 0.0


func _ready() -> void:
	player = get_parent().get_parent() as Node3D  # Player/Pouvoirs/<ce nœud>
	energy = player.get_node_or_null("Energie") as Energy


func is_active() -> bool:
	return _active_left > 0.0


## Temps d'effet restant (s).
func time_left() -> float:
	return _active_left


## Active le pouvoir (refusé s'il est déjà actif, si le joueur est mort ou sans
## assez d'énergie). Renvoie vrai s'il s'est activé.
func try_activate() -> bool:
	if not enabled or is_active() or not _can_activate():
		return false
	if energy and not energy.try_spend(energy_cost):
		return false
	_active_left = maxf(duration, 0.001)
	_on_activated()
	activated.emit(self)
	return true


func _physics_process(delta: float) -> void:
	if not enabled:
		stop()
		return
	if action != "" and InputMap.has_action(action) and Input.is_action_just_pressed(action):
		try_activate()
	if not is_active():
		return
	_active_process(delta)
	_active_left = maxf(_active_left - delta, 0.0)
	if _active_left <= 0.0:
		_on_ended()
		ended.emit(self)


## Arrête le pouvoir tout de suite.
func stop() -> void:
	if is_active():
		_active_left = 0.0
		_on_ended()
		ended.emit(self)


func _can_activate() -> bool:
	var h := player.get_node_or_null("Health") as Health
	return h == null or not h.is_dead()


func _on_activated() -> void:
	pass


func _active_process(_delta: float) -> void:
	pass


func _on_ended() -> void:
	pass
