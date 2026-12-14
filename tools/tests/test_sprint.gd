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

	# On marche d'abord 2 s, touche avant maintenue : vitesse max du perso.
	Input.action_press("forward")
	var walk := 0.0
	for i in int(hz * 2.0):
		await get_tree().physics_frame
		walk = maxf(walk, _speed(p))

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
	print("vitesse max en marche %.2f m/s, pointe pendant le sprint %.2f m/s (×%.2f)" % [walk, peak, peak / walk])
	_check(absf(peak / walk - p.sprint_multiplier) < 0.05,
		"le sprint va %.2f× plus vite que la marche (attendu ×%.2f)" % [peak / walk, p.sprint_multiplier])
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
	_check(p._get_speed_multiplier() > 1.0, "relâcher ne coupe pas le sprint")

	# Un appui bref (une frame) donne quand même un sprint complet.
	for i in int(hz):
		await get_tree().physics_frame
	Input.action_press("sprint")
	await get_tree().physics_frame
	Input.action_release("sprint")
	var tap_frames := 0
	for i in int(hz):
		await get_tree().physics_frame
		if p._get_speed_multiplier() > 1.0:
			tap_frames += 1
	_check(absf(tap_frames / hz - p.sprint_duration) < 2.0 / hz,
		"appui bref : le sprint dure %.2f s (attendu %.2f s)" % [tap_frames / hz, p.sprint_duration])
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
