extends Node
## Mesure du tir sur des ennemis qui bougent (T37). Le joueur se tourne vers
## l'ennemi le plus proche et tire 3 s, soit droit sur lui, soit en anticipant
## (il vise là où l'ennemi sera quand la balle arrivera). On compte la part des
## balles qui touchent, pour plusieurs rayons de touche des balles.
##   Godot_console.exe --headless --path . res://tools/tests/mesure_tir.tscn

const MAIN := preload("res://scenes/main.tscn")
const BANC := preload("res://tools/tests/banc.gd")
## Anticipation du tireur automatique : calée à la main (×1,3 touche le plus).
## Avec ×1, les balles arrivent ~2 m derrière l'ennemi (cause non trouvée : les
## vitesses réelles de l'ennemi, 8 m/s, et des balles, 30 m/s, sont justes).
const LEAD := 1.3
const CONFIGS := [  # [rayon de touche (m, 0 = balle visible), anticipe]
	[0.0, false], [0.0, true], [0.6, false], [0.4, true], [0.6, true], [0.8, true],
]

var _p
var _hits := 0


func _ready() -> void:
	for c in CONFIGS:
		await _run(c[0], c[1])
	get_tree().quit()


func _run(radius: float, lead: bool) -> void:
	var main := MAIN.instantiate()
	BANC.prepare(main)
	add_child(main)
	_hits = 0
	for e in get_tree().get_nodes_in_group("enemies"):
		var h: Health = e.get_node("Health")
		h.max_hp = 1000.0
		h.hp = 1000.0
		h.damaged.connect(func(_a, _s): _hits += 1)
	await _frames(30)
	_p = main.get_node("Player")
	_p.bullet_hit_radius = radius
	var shots := 0
	var cooldown := 0.0
	Input.action_press("shoot_main")
	for i in 180:
		_p._mouse_turn = _turn(get_physics_process_delta_time(), lead)
		await get_tree().physics_frame
		cooldown -= get_physics_process_delta_time()
		if cooldown <= 0.0:
			cooldown = _p.main_fire_delay
			shots += 1
	Input.action_release("shoot_main")
	await _frames(90)
	print("rayon de touche %s, %s : %d touches sur ~%d balles (%d %%)" % [
		"%.1f m" % radius if radius > 0.0 else "balle visible (0,13 m)",
		"en anticipant" if lead else "droit sur l'ennemi", _hits, shots, 100 * _hits / maxi(shots, 1)])
	main.queue_free()
	await _frames(2)


func _nearest() -> Node3D:
	var best: Node3D = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if best == null or _p.global_position.distance_to(e.global_position) < _p.global_position.distance_to(best.global_position):
			best = e
	return best


## Rotation de ce frame vers l'ennemi le plus proche, ou vers l'endroit où il
## sera à l'arrivée de la balle (deux itérations suffisent).
func _turn(delta: float, lead: bool) -> float:
	var e := _nearest()
	if e == null:
		return 0.0
	var target: Vector3 = e.global_position
	if lead:
		for k in 2:
			var t: float = _p.global_position.distance_to(target) / _p.bullet_speed
			target = e.global_position + e.velocity * t * LEAD
	var up: Vector3 = _p.get_up()
	var fwd: Vector3 = -_p.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var to: Vector3 = target - _p.global_position
	to = (to - up * to.dot(up)).normalized()
	var m := deg_to_rad(180.0) * delta
	return clampf(atan2(up.dot(fwd.cross(to)), fwd.dot(to)), -m, m)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
