class_name Energy
extends Node
## Jauge d'énergie commune à tous les pouvoirs du joueur (docs/conception.md §4,
## décision du 15/12/2026) : sprint, bouclier, trace brûlante… Chaque pouvoir a
## un coût ; sans assez d'énergie, il est refusé. La jauge se recharge en continu.

## Émis quand un pouvoir est refusé faute d'énergie (la barre clignote).
signal refused(cost: float)

## Temps (s) pour remplir la jauge depuis zéro.
@export var recharge_time := 20.0

var value := 1.0  ## énergie actuelle (0 à 1)


func _physics_process(delta: float) -> void:
	value = minf(value + delta / maxf(recharge_time, 0.01), 1.0)


func can_spend(cost: float) -> bool:
	return value >= cost - 0.0001


## Dépense `cost` si possible. Sinon ne fait rien, émet `refused` et renvoie faux.
func try_spend(cost: float) -> bool:
	if not can_spend(cost):
		refused.emit(cost)
		return false
	value = maxf(value - cost, 0.0)
	return true
