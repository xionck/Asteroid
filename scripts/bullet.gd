extends Area3D
## Une balle qui suit la courbure de la planète (elle en fait le tour
## à hauteur constante au lieu de partir tout droit dans l'espace).
## Elle disparaît au bout de `lifetime` secondes ou quand elle touche
## un objet (planète, ennemi...) autre que celui qui l'a tirée.

var planet: Node3D
var shooter: Node3D
var direction := Vector3.FORWARD  ## direction de départ (tangente à la planète)
var speed := 30.0
@export var lifetime := 2.0


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	lifetime -= delta
	if lifetime <= 0.0 or planet == null:
		queue_free()
		return

	# On fait "tourner" la balle autour du centre de la planète.
	var center := planet.global_position
	var offset := global_position - center
	var r := offset.length()
	var up := offset / r
	direction = (direction - up * direction.dot(up)).normalized()  # reste tangente
	var axis := up.cross(direction).normalized()
	var angle := speed * delta / r  # distance parcourue / rayon = angle
	global_position = center + offset.rotated(axis, angle)
	direction = direction.rotated(axis, angle)


func _on_body_entered(body: Node3D) -> void:
	if body == shooter:
		return
	queue_free()
