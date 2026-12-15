extends Node
## Tests de la mini-carte (nœud HUD/MiniCarte du joueur, docs/conception.md §3) :
## la lune en petit globe qui tourne avec le robot ; ennemis, structures et
## objectifs à leur place, face cachée invisible.
##   Godot_console.exe --headless --path . res://tools/tests/test_minimap.tscn

const MAIN := preload("res://scenes/main.tscn")
const BANC := preload("res://tools/tests/banc.gd")
const MELEE := preload("res://scenes/enemy_melee.tscn")
const TIREUR := preload("res://scenes/enemy_tireur.tscn")
const NID := preload("res://scenes/structure_nid.tscn")

var _fails := 0
var _main: Node
var _player: Node3D
var _planet: Node3D
var _map
var _hz := 60.0


func _ready() -> void:
	_hz = float(Engine.physics_ticks_per_second)
	get_tree().root.size = Vector2i(1280, 720)  # sans écran, la fenêtre est minuscule
	_main = MAIN.instantiate()
	BANC.prepare(_main, false, true)  # avec les objectifs de la base
	add_child(_main)
	await _frames(10)
	_player = _main.get_node("Player")
	_planet = get_tree().get_first_node_in_group("planets")
	_player.get_node("Health").invulnerable = true
	_map = _player.get_node("HUD/MiniCarte")
	await _placement()
	await _rotation()
	await _face_cachee()
	await _objectifs()
	print("TEST MINIMAP : ", "OK" if _fails == 0 else "%d échec(s)" % _fails)
	get_tree().quit(1 if _fails else 0)


# --- Chaque chose à sa place, le robot sous le centre, l'avant en haut --------

var _ahead: Node3D
var _behind: Node3D
var _right: Node3D
var _far: Node3D


func _placement() -> void:
	_ahead = _spawn(MELEE, 20.0, 0.0)
	_behind = _spawn(MELEE, -20.0, 0.0)
	_right = _spawn(TIREUR, 0.0, 20.0)
	_far = _spawn(MELEE, 40.0, 0.0)
	var nest := _place(NID, -15.0, -15.0)
	await _frames(3)
	var c: Vector2 = _map.globe_center()
	var me := _pt(_player)
	_check(not me.is_empty() and absf(me.pos.x - c.x) < 1.0 and me.pos.y > c.y + 10.0,
		"le robot est sous le centre du globe (%s, centre %s)" % [me.get("pos"), c])
	var a := _pt(_ahead)
	var b := _pt(_behind)
	var r := _pt(_right)
	var f := _pt(_far)
	var n := _pt(nest)
	var ok := not (a.is_empty() or b.is_empty() or r.is_empty() or f.is_empty() or n.is_empty())
	_check(ok, "les 4 ennemis et le Nid sont sur la mini-carte (même l'ennemi visible à l'écran)")
	if not ok:
		return
	_check(absf(a.pos.x - me.pos.x) < 2.0 and a.pos.y < me.pos.y - 10.0, "un ennemi devant : au-dessus du robot")
	_check(absf(b.pos.x - me.pos.x) < 2.0 and b.pos.y > me.pos.y + 10.0, "un ennemi derrière : en dessous")
	_check(r.pos.x > me.pos.x + 10.0 and absf(r.pos.y - me.pos.y) < 4.0, "un ennemi à droite : à droite")
	_check(f.pos.y < a.pos.y - 10.0, "plus loin devant = plus haut (%.0f px contre %.0f)" % [me.pos.y - f.pos.y, me.pos.y - a.pos.y])
	_check(n.kind == "structure" and n.pos.x < me.pos.x and n.pos.y > me.pos.y,
		"le Nid (derrière à gauche) : losange en bas à gauche du robot")
	_check(a.kind == "ennemi" and a.color == _ahead.data.color and r.color == _right.data.color,
		"chaque ennemi a la couleur de son type")
	var px_per_m: float = (me.pos.y - a.pos.y) / 20.0
	print("  (échelle : %.2f px par m près du robot, rayon de la lune %.0f m)" % [px_per_m,
		_player.global_position.distance_to(_planet.global_position)])
	_check(px_per_m > 0.8, "assez grand pour lire la distance près du robot (%.2f px/m)" % px_per_m)
	nest.queue_free()
	var before := _count("ennemi")
	_ahead.get_node("Health").take_damage(1000.0)
	await _frames(int(_hz * 0.5))
	_check(_count("ennemi") == before - 1, "un ennemi mort disparaît de la mini-carte (%d puis %d points)" % [before, _count("ennemi")])


# --- La mini-carte tourne avec le robot ---------------------------------------

func _rotation() -> void:
	var up: Vector3 = _player.get_up()
	_player.global_rotate(up, -PI * 0.5)  # quart de tour à droite
	await _frames(int(_hz * 1.5))  # la caméra suit
	var me := _pt(_player)
	var r := _pt(_right)
	var b := _pt(_behind)
	_check(not r.is_empty() and absf(r.pos.x - me.pos.x) < 4.0 and r.pos.y < me.pos.y - 10.0,
		"après un quart de tour à droite, l'ennemi de droite est devant (au-dessus)")
	_check(not b.is_empty() and b.pos.x > me.pos.x + 10.0,
		"… et celui de derrière est à droite")
	_player.global_rotate(up, PI * 0.5)
	await _frames(int(_hz * 1.5))


# --- Face cachée : rien ; bord : estompé -------------------------------------

func _face_cachee() -> void:
	var center := _planet.global_position
	var up: Vector3 = _player.get_up()
	var anti := _spawn(MELEE, 0.0, 0.0)
	anti.global_position = center - up * 80.0  # à l'opposé, de l'autre côté de la lune
	await _frames(3)
	_check(_pt(anti).is_empty(), "un ennemi de l'autre côté de la lune n'est pas affiché")
	anti.queue_free()
	await _frames(2)


# --- Objectifs de la base : blancs, rouges attaqués, gris détruits -------------

func _objectifs() -> void:
	var objs := get_tree().get_nodes_in_group("objectives")
	var shown := objs.filter(func(o): return not _pt(o).is_empty())
	_check(shown.size() == objs.size() and objs.size() >= 3,
		"les %d objectifs de la base sont sur la mini-carte (%d)" % [objs.size(), shown.size()])
	var o: Objective = objs[0]
	_check(_pt(o).get("color") == _map.objective_color, "un objectif intact est blanc")
	o.health.take_damage(1.0)
	await _frames(2)
	_check(_pt(o).get("color") == _map.alert_color, "un objectif attaqué passe au rouge")
	o.health.take_damage(100000.0)
	await _frames(int(_hz * 3.0))
	_check(_pt(o).get("color") == _map.destroyed_color, "un objectif détruit est gris")


# --- Outils --------------------------------------------------------------------

func _count(kind: String) -> int:
	return _map.points().filter(func(p): return p.kind == kind).size()


func _pt(n: Node) -> Dictionary:
	for p in _map.points():
		if p.node == n:
			return p
	return {}


func _ground_transform(dist: float, side: float) -> Transform3D:
	var center := _planet.global_position
	var up: Vector3 = _player.get_up()
	var fwd: Vector3 = -_player.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var right := fwd.cross(up)
	var p := _player.global_position + fwd * dist + right * side
	var dir := (p - center).normalized()
	var r := (p - center).length()
	var q := PhysicsRayQueryParameters3D.create(center + dir * (r + 30.0), center + dir * (r - 30.0), CollisionLayers.MONDE)
	var hit := get_viewport().world_3d.direct_space_state.intersect_ray(q)
	var pos: Vector3 = hit.position if not hit.is_empty() else p
	var f := (fwd - dir * fwd.dot(dir)).normalized()
	return Transform3D(Basis(f.cross(dir), dir, -f).orthonormalized(), pos)


## Ennemi immobile à `dist` m devant le robot, `side` m à droite.
func _spawn(scene: PackedScene, dist: float, side: float) -> EnemyBase:
	var e := scene.instantiate() as EnemyBase
	var t := _ground_transform(dist, side)
	e.transform = Transform3D(t.basis.rotated(t.basis.y, PI), t.origin + t.basis.y * 0.8)
	_main.add_child(e)
	e.set_physics_process(false)
	return e


func _place(scene: PackedScene, dist: float, side: float) -> EnemyStructure:
	var s := scene.instantiate() as EnemyStructure
	s.drop = false
	s.transform = _ground_transform(dist, side)
	_main.add_child(s)
	return s


func _check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  ÉCHEC ") + what)
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
