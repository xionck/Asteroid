extends Node
## Test du sprint court : durée par appui, relance, vitesse atteinte.
##   Godot_console.exe --headless --path . res://tools/tests/test_sprint.tscn
## Code de sortie 0 = tout est bon.

const MAIN := preload("res://scenes/main.tscn")

var _fails := 0


func _ready() -> void:
	var main := MAIN.instantiate()
	add_child(main)
	for e in get_tree().get_nodes_in_group("enemies"):
		e.queue_free()
	await _frames(30)
	var p = main.get_node("Player")
	var hz := float(Engine.physics_ticks_per_second)

	# On marche d'abord à vitesse normale.
	Input.action_press("forward")
	await _frames(int(hz))
	var walk := _speed(p)

	# Un appui maintenu : le sprint dure sprint_duration puis s'arrête.
	Input.action_press("sprint")
	var sprint_frames := 0
	var peak := 0.0
	for i in int(hz):
		await get_tree().physics_frame
		if p._get_speed_multiplier() > 1.0:
			sprint_frames += 1
		peak = maxf(peak, _speed(p))
	var dur := sprint_frames / hz
	print("marche %.1f m/s, pointe pendant le sprint %.1f m/s (visée %.1f)" % [walk, peak, p.move_speed * p.sprint_multiplier])
	var target: float = p.move_speed * p.sprint_multiplier
	_check(peak >= target * 0.95, "élan immédiat : la pointe atteint la vitesse de sprint")
	_check(absf(dur - p.sprint_duration) < 2.0 / hz, "le sprint dure %.2f s (attendu %.2f s)" % [dur, p.sprint_duration])
	_check(p._get_speed_multiplier() == 1.0, "touche gardée enfoncée : plus de sprint après la durée")

	# Relâcher puis réappuyer relance un sprint.
	Input.action_release("sprint")
	await _frames(2)
	Input.action_press("sprint")
	await _frames(3)  # une action simulée n'est vue qu'à la frame suivante
	_check(p._get_speed_multiplier() > 1.0, "réappuyer relance un sprint")
	Input.action_release("sprint")
	await _frames(3)
	_check(p._get_speed_multiplier() == 1.0, "relâcher coupe le sprint")
	Input.action_release("forward")

	print("TEST SPRINT : ", "OK" if _fails == 0 else "%d échec(s)" % _fails)
	get_tree().quit(1 if _fails else 0)


func _speed(p) -> float:
	var up: Vector3 = p.get_up()
	return (p.velocity - up * p.velocity.dot(up)).length()


func _check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  ÉCHEC ") + what)
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
