extends Node3D
## Grosse explosion (destruction d'une structure ennemie, docs/conception.md §5) :
## une boule de feu qui gonfle puis s'efface, un éclair de lumière, et des
## débris projetés qui retombent vers la lune. Se libère toute seule.
## Placer le nœud (global_transform) après l'avoir ajouté : son axe Y = le haut.

@export var radius := 6.0              ## rayon final de la boule de feu (m)
@export var color := Color(1.0, 0.6, 0.2)
@export var duration := 0.6            ## durée de la boule de feu (s)
@export var debris_count := 12
@export var debris_speed := 14.0       ## vitesse de départ des débris (m/s)
@export var debris_time := 1.4         ## durée de vie des débris (s)
@export var gravity := 9.0             ## chute des débris (m/s²), vers le bas local

var _t := 0.0
var _ball: MeshInstance3D
var _ball_mat: StandardMaterial3D
var _light: OmniLight3D
var _debris: Array = []                # [MeshInstance3D, vitesse locale, rotation]


func _ready() -> void:
	_ball_mat = StandardMaterial3D.new()
	_ball_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ball_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ball_mat.albedo_color = Color(1.0, 0.95, 0.7, 0.95)
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.material = _ball_mat
	_ball = MeshInstance3D.new()
	_ball.name = "BouleDeFeu"
	_ball.mesh = sphere
	_ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ball.position = Vector3(0.0, radius * 0.3, 0.0)
	_ball.scale = Vector3.ONE * 0.1
	add_child(_ball)
	_light = OmniLight3D.new()
	_light.light_color = color
	_light.light_energy = 8.0
	_light.omni_range = radius * 4.0
	_light.position = Vector3(0.0, radius * 0.5, 0.0)
	add_child(_light)
	var box := BoxMesh.new()
	box.size = Vector3(0.5, 0.35, 0.4)
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = color.darkened(0.5)
	dmat.emission_enabled = true
	dmat.emission = color
	dmat.emission_energy_multiplier = 1.5
	box.material = dmat
	for i in debris_count:
		var d := MeshInstance3D.new()
		d.mesh = box
		d.position = Vector3(0.0, 1.0, 0.0)
		var a := TAU * i / float(debris_count) + randf_range(-0.3, 0.3)
		var dir := Vector3(cos(a), randf_range(0.6, 1.4), sin(a)).normalized()
		var spin := Vector3(randf(), randf(), randf()).normalized() * randf_range(4.0, 10.0)
		add_child(d)
		_debris.append([d, dir * debris_speed * randf_range(0.6, 1.2), spin])


func _physics_process(delta: float) -> void:
	_t += delta
	var k := clampf(_t / duration, 0.0, 1.0)
	var grow := 1.0 - pow(1.0 - k, 3.0)  # gonfle vite puis ralentit
	_ball.scale = Vector3.ONE * maxf(radius * grow, 0.1)
	var c := Color(1.0, 0.95, 0.7).lerp(color, k)
	_ball_mat.albedo_color = Color(c, 0.95 * (1.0 - k))
	_ball.visible = k < 1.0
	_light.light_energy = 8.0 * (1.0 - k)
	for d in _debris:
		var m: MeshInstance3D = d[0]
		d[1] += Vector3.DOWN * gravity * delta
		m.position += d[1] * delta
		m.rotate(d[2].normalized(), d[2].length() * delta)
		if m.position.y < 0.2:
			m.position.y = 0.2
			d[1] = Vector3.ZERO
		m.scale = Vector3.ONE * clampf((debris_time - _t) / 0.4, 0.01, 1.0)
	if _t >= maxf(duration, debris_time):
		queue_free()
