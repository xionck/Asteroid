extends Ability
## Bouclier (docs/conception.md §4, décidé : « bulle qui repousse »). Une bulle
## autour du robot pendant `duration` s :
##   - le robot ne prend aucun dégât (Health invulnérable) : charges de Mêlée,
##     projectiles, zones AOE ;
##   - les projectiles ennemis qui entrent dans la bulle sont détruits ;
##   - les ennemis qui touchent la bulle sont repoussés vers l'extérieur
##     (`repel_speed`), une fois par contact (`repel_interval`).

@export var radius := 2.4              ## rayon de la bulle (m)
@export var repel_speed := 14.0        ## vitesse donnée aux ennemis repoussés (m/s)
## Taille des ennemis comptée pour le contact (m) : leur centre est repoussé à
## moins de radius + ça.
@export var enemy_margin := 0.8
@export var repel_interval := 0.3      ## un même ennemi n'est repoussé qu'une fois par intervalle (s)
@export var color := Color(0.35, 0.8, 1.0)

var _bubble: MeshInstance3D = null
var _mat: StandardMaterial3D = null
var _repelled := {}   # ennemi -> temps avant de pouvoir le repousser à nouveau
var _t := 0.0


func _ready() -> void:
	super()
	_bubble = MeshInstance3D.new()
	_bubble.name = "Bulle"
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 32
	mesh.rings = 16
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.albedo_color = Color(color, 0.22)
	_mat.rim_enabled = false
	mesh.material = _mat
	_bubble.mesh = mesh
	_bubble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bubble.visible = false
	player.add_child.call_deferred(_bubble)


func _on_activated() -> void:
	_t = 0.0
	_repelled.clear()
	_set_invulnerable(true)
	_bubble.visible = true


func _on_ended() -> void:
	_set_invulnerable(false)
	_bubble.visible = false


func _active_process(delta: float) -> void:
	_t += delta
	# Apparition rapide, puis clignote pendant la dernière demi-seconde.
	var grow := clampf(_t / 0.12, 0.2, 1.0)
	_bubble.scale = Vector3.ONE * grow
	var a := 0.22
	if time_left() < 0.5:
		a = 0.1 + 0.15 * (0.5 + 0.5 * sin(_t * TAU * 8.0))
	_mat.albedo_color = Color(color, a)
	_destroy_projectiles()
	_repel_enemies(delta)


func _set_invulnerable(on: bool) -> void:
	var h := player.get_node_or_null("Health") as Health
	if h:
		h.invulnerable = on


func _destroy_projectiles() -> void:
	for p in get_tree().get_nodes_in_group("enemy_projectiles"):
		var n := p as Node3D
		if n and not n.is_queued_for_deletion() \
				and n.global_position.distance_to(player.global_position) <= radius:
			n.queue_free()


func _repel_enemies(delta: float) -> void:
	for e in _repelled.keys():
		_repelled[e] -= delta
		if _repelled[e] <= 0.0 or not is_instance_valid(e):
			_repelled.erase(e)
	var up: Vector3 = (player.global_position - player.planet.global_position).normalized()
	for e in get_tree().get_nodes_in_group("enemies"):
		var body := e as CharacterBody3D
		if body == null or _repelled.has(body):
			continue
		var away := body.global_position - player.global_position
		if away.length() > radius + enemy_margin:
			continue
		away -= up * away.dot(up)
		if away.length_squared() < 0.0001:
			away = -player.global_basis.z
		away = away.normalized()
		var eup := up
		if "planet" in body and body.planet:
			eup = (body.global_position - body.planet.global_position).normalized()
		body.velocity = away * repel_speed + eup * maxf(body.velocity.dot(eup), 2.0)
		_repelled[body] = repel_interval
