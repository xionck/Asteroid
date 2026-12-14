class_name WaveGroup
extends Resource
## Un groupe d'ennemis d'une vague : `count` ennemis de la scène `enemy`,
## qui apparaissent un par un toutes les `interval` s, à partir de `delay` s
## après le début de la vague.

@export var enemy: PackedScene
@export var count := 4
@export var delay := 0.0       ## délai depuis le début de la vague (s)
@export var interval := 0.5    ## temps entre deux apparitions du groupe (s)
## Indice du point d'apparition (dans l'ordre du groupe `spawn_points`) ;
## -1 = un point au hasard parmi ceux loin du joueur. Tout le groupe sort du même point.
@export var spawn_point := -1
