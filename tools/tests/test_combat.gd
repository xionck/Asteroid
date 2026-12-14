extends Node
## Test automatique du combat de base (Health, Hurtbox, balles).
## Lancer sans fenêtre :
##   Godot_console.exe --headless --path . res://tools/tests/test_combat.tscn
## Code de sortie 0 = tout est bon, 1 = au moins un échec (voir la sortie).

const MAIN := preload("res://scenes/main.tscn")
const BANC := preload("res://tools/tests/banc.gd")
const BULLET := preload("res://scenes/bullet.tscn")

var _fails := 0


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	_test_health()
	var main := MAIN.instantiate()
	BANC.prepare(main)
	add_child(main)
	await _frames(10)  # laisse les persos se poser sur le sol
	var player := main.get_node("Player")
	var enemy := main.get_node("Enemy2")
	var planet: Node3D = get_tree().get_first_node_in_group("planets")
	enemy.set_physics_process(false)  # immobile : plus simple à viser

	var hp: Health = enemy.get_node("Health")
	_check(hp.hp == 5.0, "l'ennemi commence à 5 PV")
	_fire_at(enemy, player, planet, 2.0)
	await _frames(20)
	_check(hp.hp == 3.0, "une balle de 2 dégâts retire 2 PV (reste %s)" % hp.hp)

	# Une balle tirée par le joueur ne le touche pas lui-même.
	var php: Health = player.get_node("Health")
	_fire_at(player, player, planet, 5.0)
	await _frames(20)
	_check(php.hp == php.max_hp, "le joueur ne se blesse pas avec ses balles")

	# Une balle « ennemie » (autre tireur, couches ennemies) blesse le joueur.
	var b := _fire_at(player, enemy, planet, 5.0)
	b.collision_layer = CollisionLayers.PROJECTILES_ENNEMIS
	b.collision_mask = CollisionLayers.MONDE | CollisionLayers.JOUEUR | CollisionLayers.OBJECTIFS
	await _frames(20)
	_check(php.hp == php.max_hp - 5.0, "une balle ennemie blesse le joueur (PV %s)" % php.hp)

	# On achève l'ennemi : il disparaît.
	for i in 3:
		if is_instance_valid(enemy):
			_fire_at(enemy, player, planet, 1.0)
		await _frames(15)
	_check(not is_instance_valid(enemy), "l'ennemi meurt à 0 PV et disparaît")

	# Le vrai tir principal (touche, canon du bras gauche, viseur) touche un
	# ennemi immobile placé pile devant le joueur, à 15 m.
	var target := main.get_node("Enemy3")
	target.set_physics_process(false)
	var thp: Health = target.get_node("Health")
	thp.max_hp = 1000.0
	thp.hp = 1000.0
	var center := planet.global_position
	var up: Vector3 = player.get_up()
	var axis := up.cross(player._shot_direction(player.global_position)).normalized()
	var rel: Vector3 = player.global_position - center
	target.global_position = center + rel.rotated(axis, 15.0 / rel.length())
	await _frames(5)
	_check(player._aim_on_target, "le viseur est sur l'ennemi placé devant")
	Input.action_press("shoot_main")
	await _frames(60)
	Input.action_release("shoot_main")
	await _frames(30)
	var shots := int(1.0 / player.main_fire_delay)
	_check(thp.hp <= 1000.0 - shots + 1, "le tir principal touche un ennemi à 15 m devant (%d touches)" % int(1000.0 - thp.hp))

	# --- Souris : libre au lancement ; le clic qui la capture ne tire pas ---
	# (sans fenêtre, Godot ne capture jamais vraiment la souris : on vérifie la
	# logique du joueur, pas la capture elle-même)
	var hint := player.get_node("HUD/Souris") as CanvasItem
	_check(Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and hint.visible,
		"au lancement, la souris reste libre et le message « Clic pour jouer » s'affiche")
	var bullets_before := _bullets()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.parse_input_event(click)
	await _frames(20)
	_check(player._capture_click and not hint.visible and _bullets() == bullets_before,
		"un clic capture la souris, cache le message et ne tire pas (balles : %d)" % (_bullets() - bullets_before))
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	Input.parse_input_event(release)
	await _frames(3)
	Input.action_press("shoot_main")
	await _frames(3)
	Input.action_release("shoot_main")
	_check(not player._capture_click and _bullets() > bullets_before, "relâché, le clic suivant tire")

	print("TEST COMBAT : ", "OK" if _fails == 0 else "%d échec(s)" % _fails)
	get_tree().quit(1 if _fails else 0)


func _test_health() -> void:
	var h := Health.new()
	h.max_hp = 3.0
	add_child(h)
	var deaths := [0]
	h.died.connect(func(_s): deaths[0] += 1)
	_check(h.take_damage(2.0) == 2.0, "take_damage renvoie les dégâts infligés")
	h.heal(10.0)
	_check(h.hp == 3.0, "heal ne dépasse pas max_hp")
	h.take_damage(5.0)
	h.take_damage(5.0)
	_check(h.is_dead() and deaths[0] == 1, "died n'est émis qu'une fois")
	h.invulnerable = true
	h.free()


## Pose une balle à 4 m de `target`, sur la surface, qui fonce vers lui.
func _fire_at(target: Node3D, shooter: Node3D, planet: Node3D, damage: float) -> Area3D:
	var up := (target.global_position - planet.global_position).normalized()
	var side := up.cross(Vector3.RIGHT).normalized()
	var b := BULLET.instantiate()
	b.planet = planet
	b.shooter = shooter
	b.damage = damage
	b.direction = -side
	b.scale = Vector3.ONE * 0.2
	add_child(b)
	b.global_position = target.global_position + side * 4.0
	return b


func _check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  ÉCHEC ") + what)
	if not ok:
		_fails += 1


var _shots := 0  # balles créées (compteur, voir _on_node_added)


func _on_node_added(n: Node) -> void:
	if n.get_script() == preload("res://scripts/bullet.gd"):
		_shots += 1


func _bullets() -> int:
	return _shots

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
