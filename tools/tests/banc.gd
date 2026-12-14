extends RefCounted
## Banc de test : prépare la scène Main pour les tests, mesures et captures.
## À appeler entre MAIN.instantiate() et add_child(main).
##   - les vagues ne démarrent pas (résultats reproductibles) ;
##   - avec `cibles`, on ajoute 3 cibles errantes (enemy.tscn), aux places des
##     anciens ennemis de test : Enemy, Enemy2 et Enemy3.

const ERRANT := preload("res://scenes/enemy.tscn")
const CIBLES := {
	"Enemy": Vector3(81.5, 0, 0),
	"Enemy2": Vector3(0, 80, -15),
	"Enemy3": Vector3(10, 80, -12),
}


static func prepare(main: Node, cibles := true) -> void:
	var waves := main.get_node_or_null("WaveManager")
	if waves:
		waves.autostart = false
	if not cibles:
		return
	for n in CIBLES:
		var e := ERRANT.instantiate() as Node3D
		e.name = n
		e.position = CIBLES[n]
		main.add_child(e)
