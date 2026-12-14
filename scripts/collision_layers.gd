class_name CollisionLayers
## Couches de collision du projet (noms dans Projet → Paramètres → Noms des
## couches → Physique 3D). Valeurs en BITS, à combiner avec | :
##   body.collision_mask = CollisionLayers.MONDE | CollisionLayers.ENNEMIS

const MONDE := 1 << 0                ## lune, rochers, montagnes, décor
const JOUEUR := 1 << 1
const ENNEMIS := 1 << 2
const PROJECTILES_JOUEUR := 1 << 3   ## touchent : monde, ennemis, structures ennemies
const PROJECTILES_ENNEMIS := 1 << 4  ## touchent : monde, joueur, objectifs
const OBJECTIFS := 1 << 5
const STRUCTURES_ENNEMIES := 1 << 6
const ZONES := 1 << 7                ## auras de buff, zones AOE, trace brûlante
