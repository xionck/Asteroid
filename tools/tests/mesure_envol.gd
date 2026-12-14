extends Node
## Mesure de l'envol pendant le sprint : on lance des sprints dans 8 directions
## depuis le point de départ et on relève la hauteur max au-dessus du sol et le
## temps passé en l'air, jusqu'au retour à la marche.
##   Godot_console.exe --headless --path . res://tools/tests/mesure_envol.tscn

const MAIN := preload("res://scenes/main.tscn")
const BANC := preload("res://tools/tests/banc.gd")


func _ready() -> void:
	var hz := float(Engine.physics_ticks_per_second)
	var worst_h := 0.0
	var worst_air := 0.0
	for k in 8:
		var main := MAIN.instantiate()
		BANC.prepare(main)
		add_child(main)
		for e in get_tree().get_nodes_in_group("enemies"):
			e.queue_free()
		await _frames(20)
		var p = main.get_node("Player")
		p._mouse_turn = TAU * k / 8.0
		await _frames(10)
		Input.action_press("forward")
		await _frames(int(hz * 0.5))
		Input.action_press("sprint")
		var start: Vector3 = p.global_position
		var max_h := 0.0
		var air := 0.0
		var max_lag := 0.0
		for i in int(hz * 2.5):
			await get_tree().physics_frame
			var h := _height(p)
			max_h = maxf(max_h, h)
			if not p.is_on_floor():
				air += 1.0 / hz
			max_lag = maxf(max_lag, _lag(p))
		Input.action_release("sprint")
		Input.action_release("forward")
		var dist := start.distance_to(p.global_position)
		print("direction %d : hauteur max %.1f m au-dessus du sol, %.2f s en l'air, %.0f m parcourus, retard caméra max %.1f m" % [k, max_h, air, dist, max_lag])
		worst_h = maxf(worst_h, max_h)
		worst_air = maxf(worst_air, air)
		main.queue_free()
		await _frames(2)
	print("PIRE : hauteur %.1f m, %.2f s en l'air" % [worst_h, worst_air])
	get_tree().quit()


## Hauteur des pieds au-dessus du sol (origine du perso - spawn_height).
func _height(p) -> float:
	var c: Vector3 = p.planet.global_position
	var up: Vector3 = p.get_up()
	var q := PhysicsRayQueryParameters3D.create(c + up * 200.0, c, CollisionLayers.MONDE, [p.get_rid()])
	var hit: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit:
		return 0.0
	return p.global_position.distance_to(c) - hit.position.distance_to(c) - p.spawn_height


func _lag(p) -> float:
	var target: Transform3D = p.global_transform * p._camera_rest
	return p.get_node("Camera3D").global_position.distance_to(target.origin)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
