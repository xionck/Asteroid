extends Node
## Joue un scénario de tools/capture/scenarios.gd et en fait une planche de photos.
##
##   Godot_console.exe --path . --resolution 1280x720 --fixed-fps 60 \
##     res://tools/capture/scenario.tscn -- --scenario=sprint
##
## Résultat : rapports/captures/<nom>.png (non versionné), et une ligne
## « PHOTO » par photo dans la sortie (valeurs mesurées à cet instant).
## La scène Main est ajoutée sous ce nœud : il « appuie sur les touches » avant
## que le joueur les lise, à chaque frame.

const MAIN := preload("res://scenes/main.tscn")
const BANC := preload("res://tools/tests/banc.gd")
const SCENARIOS := preload("res://tools/capture/scenarios.gd")
const THUMB := Vector2i(640, 360)  ## taille d'une photo sur la planche
const COLUMNS := 3

var _name := ""
var _sc: Dictionary
var _t := 0.0
var _next_step := 0
var _next_photo := 0
var _turn_rate := 0.0  # °/s
var _aim_enemy := false  # tourner vers l'ennemi le plus proche
var _photos: Array[Image] = []
var _player: Node
var _main: Node
var _hud: Label
var _busy := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenario="):
			_name = arg.get_slice("=", 1)
	if not SCENARIOS.SCENARIOS.has(_name):
		push_error("scénario inconnu « %s ». Connus : %s" % [_name, ", ".join(SCENARIOS.SCENARIOS.keys())])
		get_tree().quit(2)
		return
	_sc = SCENARIOS.SCENARIOS[_name]
	seed(1)  # même hasard à chaque fois (points d'apparition, vitesses) : captures comparables
	_main = MAIN.instantiate()
	# Sans vagues (et avec les cibles errantes), sauf pour les scénarios « vagues » ;
	# sans objectifs à protéger, sauf pour les scénarios « objectifs ».
	BANC.prepare(_main, not _sc.get("vagues", false), _sc.get("objectifs", false), _sc.get("equipement", false))
	# Le scénario tourne aussi pendant la pause du panneau d'équipement ; la partie, non.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_main.process_mode = Node.PROCESS_MODE_PAUSABLE
	var panel := _main.get_node_or_null("HUDEquipement/Equipement")
	if panel:
		panel.capture_mouse = false
	if _sc.get("vagues", false):
		_main.get_node("WaveManager").autostart = true
	add_child(_main)
	# La fenêtre des captures n'a pas le focus (override.cfg du protocole) : on ne
	# capture pas la souris, pour ne jamais la prendre à l'utilisateur.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_player = _main.get_node("Player")
	# La souris réelle (qui passe sur la fenêtre sans focus) ne doit pas tourner le
	# robot ni la caméra : le scénario les pilote lui-même (rotation, regard).
	_player.set_process_unhandled_input(false)
	for e in _sc.get("ennemis", []):
		_spawn_enemy(e[0], e[1], e[2])
	for s in _sc.get("structures", []):
		_spawn_structure(s[0], s[1], s[2])
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(12, 8)
	_hud.add_theme_font_size_override("font_size", 30)
	_hud.add_theme_color_override("font_color", Color.WHITE)
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud.add_theme_constant_override("outline_size", 8)
	layer.add_child(_hud)
	print("SCÉNARIO %s : %s" % [_name, _sc["description"]])


func _physics_process(delta: float) -> void:
	if _sc.is_empty() or _busy:
		return
	var steps: Array = _sc["etapes"]
	while _next_step < steps.size() and steps[_next_step][0] <= _t:
		_apply(steps[_next_step])
		_next_step += 1
	if _aim_enemy:
		_player.set("_mouse_turn", _turn_to_enemy(delta))
	elif _turn_rate != 0.0:
		_player.set("_mouse_turn", deg_to_rad(_turn_rate) * delta)
	_hud.text = _status()
	var photos: Array = _sc["photos"]
	if _next_photo < photos.size() and _t >= photos[_next_photo]:
		_next_photo += 1
		_take_photo()
	elif _t >= _sc["duree"] and _next_photo >= photos.size():
		_finish()
	_t += delta


func _apply(step: Array) -> void:
	match step[1]:
		"appui":
			Input.action_press(step[2])
		"relache":
			Input.action_release(step[2])
		"rotation":
			_turn_rate = step[2]
		"viser":
			_aim_enemy = step[2]
		"detruire":
			if step[2] == "robot":
				_player.get_node("Health").take_damage(100000.0)
			elif step[2] == "structures":
				for s in get_tree().get_nodes_in_group("enemy_structures"):
					s.health.take_damage(100000.0)
			else:
				for o in get_tree().get_nodes_in_group("objectives"):
					o.health.take_damage(100000.0)
		"energie":
			_player.energy = step[2]
		"equipement":
			var panel := _main.get_node("HUDEquipement/Equipement")
			if step[2] == "lancer":
				panel.choose(panel.selected_id())
			else:
				panel.select(step[2])
		"regard":
			_player.set("_look_pitch", deg_to_rad(step[2]))
		_:
			push_error("commande inconnue : %s" % step[1])


## Une ligne de valeurs utiles, affichée sur la photo et écrite dans la sortie.
func _status() -> String:
	var up: Vector3 = _player.get_up()
	var v: Vector3 = _player.velocity
	var horiz := (v - up * v.dot(up)).length()
	var target: Transform3D = _player.global_transform * _player._camera_rest
	var lag: float = _player.get_node("Camera3D").global_position.distance_to(target.origin)
	var sol := "au sol" if _player.is_on_floor() else "en l'air"
	var sprint := ("  SPRINT" if _player._sprint_left > 0.0 else "") + "  énergie %d %%" % roundi(_player.energy * 100.0)
	var cible := "  viseur SUR CIBLE" if _player._aim_on_target else ""
	for a in _player.get_node("Pouvoirs").get_children():
		if a is Ability and a.is_active():
			sprint += "  " + a.display_name.to_upper()
	var hp: float = _player.get_node("Health").hp
	var enemies := get_tree().get_nodes_in_group("enemies").size()
	var base := ""
	for o in get_tree().get_nodes_in_group("objectives"):
		base += " %d" % int(o.health.hp)
	if base != "":
		base = "  base" + base
	return "%s  t=%.2f s%s\n%.1f m/s  %s  caméra -%.1f m\nPV %d  ennemis %d%s%s" % [
		_name, _t, sprint, horiz, sol, lag, int(hp), enemies, base, cible]


func _take_photo() -> void:
	_busy = true
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.resize(THUMB.x, THUMB.y, Image.INTERPOLATE_BILINEAR)
	_photos.append(img)
	print("PHOTO %d | %s" % [_photos.size(), _hud.text.replace("\n", " | ")])
	_busy = false


func _finish() -> void:
	set_physics_process(false)
	for a in InputMap.get_actions():
		Input.action_release(a)
	var rows := ceili(_photos.size() / float(COLUMNS))
	var cols := mini(COLUMNS, _photos.size())
	var sheet := Image.create(cols * THUMB.x, rows * THUMB.y, false, _photos[0].get_format())
	for i in _photos.size():
		sheet.blit_rect(_photos[i], Rect2i(Vector2i.ZERO, THUMB),
			Vector2i((i % COLUMNS) * THUMB.x, (i / COLUMNS) * THUMB.y))
	var dir := ProjectSettings.globalize_path("res://rapports/captures")
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join(_name + ".png")
	sheet.save_png(path)
	print("PLANCHE : ", path)
	get_tree().quit()


## Rotation de ce frame pour viser l'ennemi le plus proche (180 °/s max), en
## anticipant : on vise où il sera à l'arrivée de la balle (×1,3, voir mesure_tir.gd).
func _turn_to_enemy(delta: float) -> float:
	var up: Vector3 = _player.get_up()
	var best: Node3D = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if best == null or _player.global_position.distance_to(e.global_position) \
				< _player.global_position.distance_to(best.global_position):
			best = e
	if best == null:
		return 0.0
	var fwd: Vector3 = -_player.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var target: Vector3 = best.global_position
	for k in 2:
		var t: float = _player.global_position.distance_to(target) / _player.bullet_speed
		target = best.global_position + best.velocity * t * 1.3
	var to: Vector3 = target - _player.global_position
	to = (to - up * to.dot(up)).normalized()
	var err := atan2(up.dot(fwd.cross(to)), fwd.dot(to))
	var m := deg_to_rad(180.0) * delta
	return clampf(err, -m, m)


## Pose un ennemi (`scene` : chemin de sa scène) à `dist` m devant le joueur,
## décalé de `side` m sur sa droite, tourné vers lui.
func _spawn_enemy(scene: String, dist: float, side: float) -> void:
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	var p: Node3D = _player
	var up: Vector3 = (p.global_position - planet.global_position).normalized()
	var fwd: Vector3 = -p.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var pos: Vector3 = p.global_position + fwd * dist + fwd.cross(up) * side
	var dir := (pos - planet.global_position).normalized()
	pos = planet.global_position + dir * (p.global_position.distance_to(planet.global_position) + 1.0)
	var look := p.global_position - pos
	look -= dir * look.dot(dir)
	var e := (load(scene) as PackedScene).instantiate() as Node3D
	e.transform = Transform3D(Basis.looking_at(look.normalized(), dir), pos)
	_main.add_child(e)


## Structure ennemie qui tombe du ciel à `dist` m devant le robot, `side` m à droite.
func _spawn_structure(scene: String, dist: float, side: float) -> void:
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	var p: Node3D = _player
	var up: Vector3 = (p.global_position - planet.global_position).normalized()
	var fwd: Vector3 = -p.global_basis.z
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var pos: Vector3 = p.global_position + fwd * dist + fwd.cross(up) * side
	var dir := (pos - planet.global_position).normalized()
	var r := pos.distance_to(planet.global_position)
	var q := PhysicsRayQueryParameters3D.create(planet.global_position + dir * (r + 30.0),
			planet.global_position + dir * (r - 30.0), CollisionLayers.MONDE)
	var hit := get_viewport().world_3d.direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		pos = hit.position
	var f := (fwd - dir * fwd.dot(dir)).normalized()
	var s := (load(scene) as PackedScene).instantiate() as Node3D
	s.transform = Transform3D(Basis(f.cross(dir), dir, -f).orthonormalized(), pos)
	_main.add_child(s)
