class_name Health
extends Node
## Composant de points de vie, à mettre en enfant de tout ce qui peut prendre
## des dégâts (joueur, ennemis, objectifs, structures ennemies).
## Les dégâts passent TOUJOURS par take_damage() : en multijoueur, c'est la
## seule fonction à réserver au serveur.

## Émis à chaque dégât reçu (après la baisse des PV).
signal damaged(amount: float, source: Node)
## Émis une seule fois, quand les PV tombent à 0.
signal died(source: Node)
## Émis quand les PV changent (dégât ou soin) : pratique pour le HUD.
signal hp_changed(hp: float, max_hp: float)
## Émis quand le bouclier absorbe un coup (`amount` = part absorbée).
signal shield_hit(amount: float, source: Node)

@export var max_hp := 10.0  ## points de vie maximum
## Tant que c'est vrai, take_damage() ne fait rien (bouclier, apparition…).
@export var invulnerable := false

var hp := 0.0
## Bouclier : points de dégâts absorbés AVANT les PV (ex. bouclier donné aux
## ennemis par un Générateur de bouclier). 0 = pas de bouclier.
var shield := 0.0


func _ready() -> void:
	hp = max_hp


func is_dead() -> bool:
	return hp <= 0.0


## Inflige `amount` dégâts. `source` = celui qui a tiré / frappé (peut être null).
## Le bouclier absorbe d'abord ce qu'il peut. Retourne les PV réellement perdus.
func take_damage(amount: float, source: Node = null) -> float:
	if amount <= 0.0 or invulnerable or is_dead():
		return 0.0
	if shield > 0.0:
		var absorbed := minf(shield, amount)
		shield -= absorbed
		amount -= absorbed
		shield_hit.emit(absorbed, source)
		if amount <= 0.0:
			return 0.0
	var dealt := minf(amount, hp)
	hp -= dealt
	damaged.emit(dealt, source)
	hp_changed.emit(hp, max_hp)
	if is_dead():
		died.emit(source)
	return dealt


## Rend `amount` PV (sans dépasser max_hp). Sans effet sur un mort.
func heal(amount: float) -> void:
	if amount <= 0.0 or is_dead():
		return
	hp = minf(hp + amount, max_hp)
	hp_changed.emit(hp, max_hp)
