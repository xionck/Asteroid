extends Ability
## Trace brûlante (docs/conception.md §4, décidé : touche à part). Pendant
## `duration` s, le robot laisse au sol une traînée de feu : une flamme tous les
## `spacing` m parcourus. Chaque flamme brûle `patch_lifetime` s. Un ennemi qui
## se trouve sur la traînée perd `damage_per_second` PV par seconde (par paliers
## de `tick` s, sans cumul si plusieurs flammes le touchent). Les dégâts viennent
## du joueur : l'ennemi brûlé se tourne vers lui (agro, §2).
## La traînée vit dans le niveau (pas sur le robot) : elle reste où elle a été posée.

const TRAIL_SCRIPT := preload("res://scripts/burn_trail.gd")

@export var spacing := 1.0             ## distance entre deux flammes (m)
@export var patch_lifetime := 2.5      ## durée de vie d'une flamme (s)
@export var patch_radius := 1.2        ## rayon de brûlure d'une flamme (m)
@export var damage_per_second := 4.0   ## dégâts par seconde sur la traînée
@export var tick := 0.25               ## intervalle entre deux dégâts (s)

var _trail: Node3D = null              # traînée en cours (une par activation)
var _last_drop := Vector3.INF


func _on_activated() -> void:
	_trail = TRAIL_SCRIPT.new()
	_trail.name = "TraceBrulante"
	_trail.source = player
	_trail.planet = player.planet
	_trail.lifetime = patch_lifetime
	_trail.radius = patch_radius
	_trail.damage_per_second = damage_per_second
	_trail.tick = tick
	player.get_parent().add_child(_trail)
	_last_drop = Vector3.INF
	_drop()


func _active_process(_delta: float) -> void:
	if _last_drop == Vector3.INF or player.global_position.distance_to(_last_drop) >= spacing:
		_drop()


func _on_ended() -> void:
	if is_instance_valid(_trail):
		_trail.close()  # plus de nouvelles flammes : elle disparaîtra avec la dernière
	_trail = null


func _drop() -> void:
	if not is_instance_valid(_trail):
		return
	# Plusieurs flammes d'un coup si le robot va très vite (sprint : ~0,8 m par frame).
	var from := _last_drop if _last_drop != Vector3.INF else player.global_position
	var to := player.global_position
	var d := from.distance_to(to)
	var n := maxi(1, int(d / spacing)) if _last_drop != Vector3.INF else 1
	for i in n:
		var p := to if _last_drop == Vector3.INF else from.lerp(to, float(i + 1) / n)
		_trail.add_patch(p)
	_last_drop = to
