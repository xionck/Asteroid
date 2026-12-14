extends Node
## Mesure de la visée (T21) : angle de tir, point visé, position du viseur et
## altitude des balles, au regard 0 puis en regardant 10° plus haut.
## Godot_console.exe --path . --resolution 1280x720 res://tools/tests/mesure_visee.tscn
## Capture d'écran : user://visee.png

const MAIN := preload("res://scenes/main.tscn")
const BANC := preload("res://tools/tests/banc.gd")


func _ready() -> void:
	var main := MAIN.instantiate()
	BANC.prepare(main)
	add_child(main)
	await _frames(30)
	var p = main.get_node("Player")
	for look in [0.0, 10.0, -10.0]:
		p._look_pitch = deg_to_rad(look)
		await _frames(5)
		await _measure(main, p, look)
		await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://visee_%+d.png" % int(look))
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("user://visee.png")
	print("capture : ", ProjectSettings.globalize_path("user://visee.png"))
	get_tree().quit()


func _measure(main: Node, p, look: float) -> void:
	var c: Vector3 = p.planet.global_position
	var up: Vector3 = p.get_up()
	var size := get_viewport().get_visible_rect().size
	print("--- regard %+.0f° ---" % look)
	print("angle de tir %.1f°, point visé à %.1f m, %.2f m au-dessus du sol, viseur à l'écran %s" % [
		rad_to_deg(p._aim_pitch), p._aim_point.distance_to(p.global_position),
		p._aim_point.distance_to(c) - _ground_radius(p, (p._aim_point - c).normalized()),
		p.get_node("HUD/Viseur").position / size])
	p._shoot(0.0, "ArmeGauche", 0.0)
	var b: Node3D = main.get_children().filter(func(n): return n.has_method("_on_area_entered"))[-1]
	var t := 0.0
	while is_instance_valid(b) and t <= 2.0:
		var bu := (b.global_position - c).normalized()
		print("  t=%.2fs  %.1f m parcourus au sol, altitude %.2f m" % [t,
			bu.angle_to(up) * 80.0, b.global_position.distance_to(c) - _ground_radius(p, bu)])
		await _frames(15)
		t += 0.25
	print("  balle %s" % ("toujours en vol" if is_instance_valid(b) else "arrêtée (contact ou fin de vie)"))


func _ground_radius(p: Node3D, dir: Vector3) -> float:
	var c: Vector3 = p.planet.global_position
	var q := PhysicsRayQueryParameters3D.create(c + dir * 200.0, c, CollisionLayers.MONDE)
	var hit := p.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position.distance_to(c) if hit else 80.0


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
