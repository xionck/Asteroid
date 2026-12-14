class_name EnemyData
extends Resource
## Statistiques d'un type d'ennemi (une ressource .tres par type, dans
## data/ennemis/). Lues par enemy_base.gd au démarrage de l'ennemi.
## Voir docs/conception.md §5.

@export var display_name := "Ennemi"
@export var max_hp := 3.0                 ## points de vie
@export var move_speed := 10.0            ## vitesse de marche (m/s)
## Écart de vitesse au hasard d'un ennemi à l'autre (0.1 = ±10 %) : des
## vitesses variées obligent à anticiper chaque cible différemment.
@export_range(0.0, 0.5) var speed_variation := 0.1
@export var turn_speed := 3.0             ## vitesse de rotation (radians/s)
@export var damage := 10.0                ## dégâts d'une attaque
@export var attack_range := 8.0           ## distance à la cible où il lance son attaque (m)
@export var attack_cooldown := 0.8        ## délai minimal entre deux attaques (s), compté depuis le début de la charge
@export var score := 10                   ## points rapportés quand il meurt
@export var color := Color(0.55, 1.0, 0.1) ## couleur d'identification du type
## Ciblage (docs/conception.md §2) : il attaque l'objectif le plus proche, mais
## se tourne vers un joueur qui passe à moins de `aggro_range` m…
@export var aggro_range := 12.0
## …ou qui vient de le toucher : il le poursuit alors pendant `aggro_time` s.
@export var aggro_time := 5.0
