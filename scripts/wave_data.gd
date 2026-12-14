class_name WaveData
extends Resource
## Une vague : la liste de ses groupes d'ennemis (une ressource .tres par
## vague, dans data/vagues/). La vague est finie quand tous ses ennemis sont morts.

@export var groups: Array[WaveGroup] = []


## Nombre total d'ennemis de la vague.
func enemy_count() -> int:
	var n := 0
	for g in groups:
		if g:
			n += g.count
	return n
