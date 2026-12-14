extends Node
## Mesure du retour de la caméra après un sprint (T20).
## Godot_console.exe --headless --path . res://tools/tests/mesure_camera.tscn
## Le robot sprinte 2 s puis s'arrête ; on mesure le retard de la caméra (écart
## entre sa position et sa place de repos) et le temps pour revenir sous 0,3 m.

const MAIN := preload("res://scenes/main.tscn")


func _ready() -> void:
	var main := MAIN.instantiate()
	add_child(main)
	for e in get_tree().get_nodes_in_group("enemies"):
		e.queue_free()
	await _frames(30)
	var p = main.get_node("Player")
	Input.action_press("forward")
	Input.action_press("sprint")
	var max_lag := 0.0
	for i in 120:
		await get_tree().physics_frame
		max_lag = maxf(max_lag, _lag(p))
	print("retard max pendant le sprint : %.2f m" % max_lag)
	# Fin du sprint : on lâche le sprint, on continue d'avancer en marche.
	Input.action_release("sprint")
	var t := 0.0
	var back := -1.0
	while t < 3.0:
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		if back < 0.0 and _lag(p) < 0.3:
			back = t
	print("fin du sprint → caméra revenue (< 0,3 m) en %.2f s" % back)
	Input.action_release("forward")
	get_tree().quit()


## Écart entre la caméra et sa place si elle était fixée au joueur.
func _lag(p) -> float:
	var target: Transform3D = p.global_transform * p._camera_rest
	return p.get_node("Camera3D").global_position.distance_to(target.origin)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
