extends Node
## Mesure de l'élastique de la caméra pendant un sprint (T20, T33).
## Godot_console.exe --headless --path . res://tools/tests/mesure_camera.tscn
## Le robot avance, sprinte (touche maintenue), et on mesure le retard de la
## caméra (écart avec sa place de repos), puis le temps de retour sous 0,3 m
## compté à partir de la FIN du sprint (sprint_duration), pas du relâchement.

const MAIN := preload("res://scenes/main.tscn")
const BANC := preload("res://tools/tests/banc.gd")


func _ready() -> void:
	var main := MAIN.instantiate()
	BANC.prepare(main)
	add_child(main)
	for e in get_tree().get_nodes_in_group("enemies"):
		e.queue_free()
	await _frames(30)
	var p = main.get_node("Player")
	var dt := 1.0 / Engine.physics_ticks_per_second
	Input.action_press("forward")
	await _frames(20)
	Input.action_press("sprint")
	var max_lag := 0.0
	var lag_at_end := -1.0
	var t_after := 0.0
	var back := -1.0
	var started := false
	for i in int(3.0 / dt):
		await get_tree().physics_frame
		var lag := _lag(p)
		max_lag = maxf(max_lag, lag)
		if p._sprint_left > 0.0:
			started = true
		elif started:
			if lag_at_end < 0.0:
				lag_at_end = lag
			t_after += dt
			if back < 0.0 and lag < 0.3:
				back = t_after
	print("retard max : %.2f m (plafond %.1f m)" % [max_lag, p.camera_max_lag])
	print("retard à la fin du sprint : %.2f m → revenue (< 0,3 m) en %.2f s après la fin du sprint" % [lag_at_end, back])
	Input.action_release("sprint")
	Input.action_release("forward")
	get_tree().quit()


## Écart entre la caméra et sa place si elle était fixée au joueur.
func _lag(p) -> float:
	var target: Transform3D = p.global_transform * p._camera_rest
	return p.get_node("Camera3D").global_position.distance_to(target.origin)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
