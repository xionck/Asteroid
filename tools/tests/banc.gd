extends RefCounted
## Banc de test : prépare la scène Main pour les tests, mesures et captures.
## À appeler entre MAIN.instantiate() et add_child(main).
##   - les vagues ne démarrent pas (résultats reproductibles) ;
##   - la fin de partie ne met pas le jeu en pause ;
##   - avec `cibles`, on ajoute 3 cibles errantes (enemy.tscn), aux places des
##     anciens ennemis de test : Enemy, Enemy2 et Enemy3 ;
##   - sans `equipement`, on retire le panneau d'équipement (pas de pause au
##     départ) : tous les pouvoirs restent actifs ;
##   - sans `objectifs`, on retire les objectifs à protéger : les ennemis
##     visent alors le joueur (comme avant l'étape 3), et la base ne peut pas
##     être détruite.

const ERRANT := preload("res://scenes/enemy.tscn")
const CIBLES := {
	"Enemy": Vector3(81.5, 0, 0),
	"Enemy2": Vector3(0, 80, -15),
	"Enemy3": Vector3(10, 80, -12),
}


static func prepare(main: Node, cibles := true, objectifs := false, equipement := false) -> void:
	if not equipement:
		# Pas de panneau d'équipement : pas de pause au départ, tous les pouvoirs actifs.
		var hud := main.get_node_or_null("HUDEquipement")
		if hud:
			main.remove_child(hud)
			hud.free()
	var waves := main.get_node_or_null("WaveManager")
	if waves:
		waves.autostart = false
	var game := main.get_node_or_null("GameState")
	if game:
		game.pause_on_end = false
	if not objectifs:
		var objs := main.get_node_or_null("Objectifs")
		if objs:
			main.remove_child(objs)
			objs.free()
	if not cibles:
		return
	for n in CIBLES:
		var e := ERRANT.instantiate() as Node3D
		e.name = n
		e.position = CIBLES[n]
		main.add_child(e)
