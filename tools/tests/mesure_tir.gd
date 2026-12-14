extends Node
## Mesure du tir sur des ennemis qui bougent (T37) : le joueur se tourne vers
## l'ennemi le plus proche et tire ; pour chaque balle, on note où elle passe
## au plus près de lui (écart dans le sens de sa marche, sur le côté, en hauteur).
##   Godot_console.exe --headless --path . res://tools/tests/mesure_tir.tscn

const MAIN := preload("res://scenes/main.tscn")

var _p
var _center: Vector3
var _best := {}  # balle -> [distance, écart avant/arrière, écart côté, écart hauteur, distance de l'ennemi]


func _ready() -> void:
	var main := MAIN.instantiate()
	add_child(main)
	await _frames(30)
	_p = main.get_node("Player")
	_center = _p.planet.global_position
	var e0 = _nearest()
	print("ennemi visé : %s à %.1f m, vitesse %.1f m/s ; balles %.0f m/s" % [
		e0.name, e0.global_position.distance_to(_p.global_position), e0.velocity.length(), _p.bullet_speed])
	Input.action_press("shoot_main")
	for i in 150:
		_p._mouse_turn = _turn(get_physics_process_delta_time())
		await get_tree().physics_frame
		_track()
	Input.action_release("shoot_main")
	await _frames(90)
	var hits := 0
	for b in _best:
		var v: Array = _best[b]
		if v[0] < 0.75:
			hits += 1
	print("%d balles suivies, %d passées à moins de 0,75 m d'un ennemi" % [_best.size(), hits])
	var n := 0
	for b in _best:
		var v: Array = _best[b]
		n += 1
		if n % 3 == 0:
			print("  balle : au plus près %.2f m (en avant %+.2f, côté %+.2f, hauteur %+.2f) ennemi à %.1f m" % v)
	get_tree().quit()


func _nearest() -> Node3D:
	var best: Node3D = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if best == null or _p.global_position.distance_to(e.global_position) < _p.global_position.distance_to(best.global_position):
			best = e
	return best


func _turn(delta: float) -> float:
	var e := _nearest()
	if e == null:
		return 0.0
	var up: Vector3 = _p.get_up()
	var fwd: Vector3 = -_p.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var to: Vector3 = e.global_position - _p.global_position
	to = (to - up * to.dot(up)).normalized()
	var m := deg_to_rad(180.0) * delta
	return clampf(atan2(up.dot(fwd.cross(to)), fwd.dot(to)), -m, m)


func _track() -> void:
	for b in get_tree().root.find_children("*", "Area3D", true, false):
		if b.get("shooter") != _p:
			continue
		for e in get_tree().get_nodes_in_group("enemies"):
			var hb: Vector3 = e.get_node("Hurtbox").global_position
			var d: float = b.global_position.distance_to(hb)
			if not _best.has(b) or d < _best[b][0]:
				var up := (hb - _center).normalized()
				var mv: Vector3 = e.velocity - up * e.velocity.dot(up)
				var ahead: Vector3 = mv.normalized() if mv.length() > 0.1 else -e.global_basis.z
				var side := up.cross(ahead)
				var rel: Vector3 = b.global_position - hb
				_best[b] = [d, rel.dot(ahead), rel.dot(side), rel.dot(up),
					hb.distance_to(_p.global_position)]


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
