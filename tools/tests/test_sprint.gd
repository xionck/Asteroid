extends Node
## Test du sprint court : durée par appui, relance, vitesse atteinte.
##   Godot_console.exe --headless --path . res://tools/tests/test_sprint.tscn
## Code de sortie 0 = tout est bon.

const MAIN := preload("res://scenes/main.tscn")
const BANC := preload("res://tools/tests/banc.gd")

var _fails := 0


func _ready() -> void:
	var main := MAIN.instantiate()
	BANC.prepare(main)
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

	# Freinage net : après le sprint, retour à la marche en sprint_end_brake_time,
	# même si le relief fait décoller le robot.
	Input.action_release("sprint")
	p.energy = 1.0
	await _frames(int(hz))
	await _tap()
	while p._get_speed_multiplier() > 1.0:
		await get_tree().physics_frame
	var brake_frames := 0
	while _speed(p) > p.move_speed + 0.5 and brake_frames < int(hz * 3):
		await get_tree().physics_frame
		brake_frames += 1
	_check(brake_frames / hz <= p.sprint_end_brake_time + 0.1,
		"retour à la marche %.2f s après le sprint (attendu ≤ %.2f s)" % [brake_frames / hz, p.sprint_end_brake_time + 0.1])

	p.energy = 1.0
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
	p.energy = 1.0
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
	# Barre d'énergie : un sprint coûte sprint_energy_cost, refusé sans assez
	# d'énergie, recharge complète en recharge_time (jauge commune Energie).
	p.energy = 1.0
	await _tap()
	_check(absf(p.energy - (1.0 - p.sprint_energy_cost)) < 0.01, "un sprint coûte %d %% (reste %.2f)" % [roundi(p.sprint_energy_cost * 100.0), p.energy])
	await _frames(int(hz * 0.5))
	await _tap()
	_check(p.energy < 0.05, "deux sprints vident la barre (reste %.2f)" % p.energy)
	await _frames(int(hz * 0.5))
	await _tap()
	_check(p._get_speed_multiplier() == 1.0, "barre vide : l'appui est refusé")
	var e0: float = p.energy
	await _frames(int(hz))
	var recharge: float = p.get_node("Energie").recharge_time
	var rate: float = (p.energy - e0) * recharge
	_check(absf(rate - 1.0) < 0.05, "recharge : barre pleine en %.1f s (attendu %.1f s)" % [recharge / maxf(rate, 0.001), recharge])

	# --- Caméra : un sprint, puis retour derrière le robot sans à-coup ---
	p.energy = 1.0
	await _frames(int(hz))
	var cam: Camera3D = p.get_node("Camera3D")
	var dt := 1.0 / hz
	var rest_lead := _cam_lead(p)  # avance de la caméra en marche (référence)
	var prev_pos := cam.global_position
	var prev_v := Vector3.ZERO
	var v_cam := 0.0
	var v_robot := 0.0
	var acc_max := 0.0
	var lead_max := -INF
	var ended := -1.0
	var back := -1.0
	await _tap()
	for i in int(hz * 1.5):
		await get_tree().physics_frame
		var v := (cam.global_position - prev_pos) / dt
		prev_pos = cam.global_position
		# Mesuré pendant le sprint et le retour de la caméra seulement : sans les 2
		# premiers frames (départ du sprint, et prev_pos pris avant l'appui), ni
		# après le retour (le robot peut alors se cogner à un rocher en marchant).
		if i >= 2 and back < 0.0:
			acc_max = maxf(acc_max, ((v - prev_v) / dt).length())
			v_cam = maxf(v_cam, v.length())
		prev_v = v
		v_robot = maxf(v_robot, _speed(p))
		if p._sprint_left <= 0.0:
			if ended < 0.0:
				ended = i * dt
			lead_max = maxf(lead_max, _cam_lead(p))
			var target: Transform3D = p.global_transform * p._camera_rest
			if back < 0.0 and cam.global_position.distance_to(target.origin) < 0.3:
				back = i * dt - ended
	_check(v_cam <= v_robot + 1.0,
		"caméra : jamais plus rapide que le robot (%.0f m/s, robot %.0f m/s)" % [v_cam, v_robot])
	_check(lead_max <= rest_lead + 0.1,
		"caméra : au retour, elle ne dépasse pas sa place (%.2f m, en marche %.2f m)" % [lead_max, rest_lead])
	_check(acc_max <= 250.0, "caméra : pas d'à-coup (accélération max %.0f m/s²)" % acc_max)
	_check(back > 0.0 and back <= p.camera_return_time + 0.2,
		"caméra : revenue derrière le robot %.2f s après la fin du sprint" % back)
	Input.action_release("forward")

	print("TEST SPRINT : ", "OK" if _fails == 0 else "%d échec(s)" % _fails)
	get_tree().quit(1 if _fails else 0)


func _speed(p) -> float:
	var up: Vector3 = p.get_up()
	return (p.velocity - up * p.velocity.dot(up)).length()


## Avance de la caméra sur sa place de repos, vers l'avant du robot (m) :
## positive = elle est passée devant sa place.
func _cam_lead(p) -> float:
	var target: Transform3D = p.global_transform * p._camera_rest
	var fwd: Vector3 = -p.global_basis.z
	return (p.get_node("Camera3D").global_position - target.origin).dot(fwd)


func _check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  ÉCHEC ") + what)
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Appui d'une frame sur le sprint (vu à la frame suivante).
func _tap() -> void:
	Input.action_press("sprint")
	await get_tree().physics_frame
	Input.action_release("sprint")
	await get_tree().physics_frame

