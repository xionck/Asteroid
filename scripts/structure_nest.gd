extends EnemyStructure
## Nid (structure ennemie, docs/conception.md §5) : une fois posé, il fait sortir
## une larve (petit Mêlée) toutes les `spawn_interval` s, sans dépasser
## `max_alive` larves vivantes à la fois, jusqu'à ce qu'il soit détruit.
## Pendant une vague, les larves comptent dans la vague (WaveManager.track).

@export var larva: PackedScene = preload("res://scenes/enemy_larve.tscn")
@export var first_delay := 1.5      ## première larve après la pose (s)
@export var spawn_interval := 4.0   ## temps entre deux larves (s)
@export var max_alive := 4          ## larves vivantes au plus en même temps
@export var spawn_distance := 3.0   ## distance de sortie autour du nid (m)

var spawned := 0                    # larves sorties depuis la pose
var _left := 0.0
var _alive: Array[Node] = []
var _pulse := 0.0


func _on_landed() -> void:
	_left = first_delay


func _physics_process(delta: float) -> void:
	super(delta)
	if not active:
		return
	_alive = _alive.filter(func(n): return is_instance_valid(n) and n.is_inside_tree())
	_left -= delta
	_pulse = maxf(_pulse - delta, 0.0)
	var visual := get_node_or_null("Visuel") as Node3D
	if visual:
		visual.scale = Vector3.ONE * (1.0 + 0.12 * sin(_pulse / 0.4 * PI))
	if _left <= 0.0 and _alive.size() < max_alive:
		_left = spawn_interval
		_spawn_larva()


func alive_count() -> int:
	return _alive.filter(func(n): return is_instance_valid(n)).size()


func _spawn_larva() -> void:
	if larva == null:
		return
	var up := global_basis.y
	var side := global_basis.x.rotated(up, randf() * TAU)
	var pos := global_position + side * spawn_distance + up * 1.0
	var e := larva.instantiate() as Node3D
	e.transform = Transform3D(Basis.looking_at(side, up), pos)
	_alive.append(e)
	spawned += 1
	_pulse = 0.4
	var waves := get_tree().get_first_node_in_group("wave_manager")
	if waves and waves.has_method("track"):
		waves.track(e)
	get_parent().add_child(e)
