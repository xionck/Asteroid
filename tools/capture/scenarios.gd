extends RefCounted
## Scénarios de capture du protocole de test (voir docs/protocole_test.md).
##
## Chaque scénario est joué sans clavier : on « appuie sur les touches » à des
## instants donnés, et on prend des photos à d'autres instants. Les photos sont
## assemblées en une planche PNG (rapports/captures/<nom>.png), avec en haut de
## chaque photo l'instant et les valeurs utiles (vitesse, sol, caméra, PV…).
##
## Étapes : [instant (s), commande, valeur]
##   "appui" / "relache" : action d'entrée (voir project.godot, section input)
##   "rotation"          : vitesse de rotation du robot (°/s, + = à gauche), 0 = arrêt
##   "regard"            : regard haut / bas de la caméra (°, + = vers le haut)
##   "viser"             : true = vise l'ennemi le plus proche en anticipant sa marche
## Clé "vagues": true = les vraies vagues démarrent (sinon : pas de vagues,
## 3 cibles errantes, voir tools/tests/banc.gd).
## Clé "objectifs": true = les objectifs à protéger restent (sinon ils sont
## retirés et les ennemis visent le joueur).
## Clé "ennemis": [[scène, distance devant (m), décalage à droite (m)], …] = ennemis
## posés face au robot au départ.
##   "detruire"          : "base" (tous les objectifs) ou "robot" : fin de partie
##   "energie"           : remplit la jauge d'énergie à cette valeur (0 à 1)
##   "equipement"        : sélectionne une carte du panneau d'équipement (Bouclier,
##                         TraceBrulante, SprintOffensif), ou "lancer" la partie
## Clé "equipement": true = le panneau d'équipement reste (partie en pause au départ).
## Clé "structures": [[scène, distance devant (m), décalage à droite (m)], …] = structures
## ennemies qui tombent du ciel au départ. Commande "detruire" "structures" : les détruit.
##
## Pour tester une nouvelle feature : ajouter un scénario ici, puis
##   bash tools/protocole.sh capture <nom>

const SCENARIOS := {
	"sprint": {
		"description": "Marche, un appui bref sur sprint, puis retour à la marche (élastique caméra).",
		"duree": 2.6,
		"etapes": [
			[0.2, "appui", "forward"],
			[1.0, "appui", "sprint"],
			[1.05, "relache", "sprint"],
		],
		"photos": [0.9, 1.1, 1.3, 1.45, 1.8, 2.5],
	},
	"saut": {
		"description": "Marche puis saut : hauteur, temps en l'air, caméra.",
		"duree": 3.0,
		"etapes": [
			[0.2, "appui", "forward"],
			[1.0, "appui", "jump"],
			[1.1, "relache", "jump"],
		],
		"photos": [0.9, 1.2, 1.5, 1.8, 2.2, 2.8],
	},
	"combat": {
		"description": "Le joueur vise l'ennemi le plus proche en anticipant sa marche et tire en continu.",
		"duree": 4.2,
		"etapes": [
			[0.1, "viser", true],
			[0.5, "appui", "shoot_main"],
			[2.5, "appui", "shoot_secondary"],
			[2.6, "relache", "shoot_secondary"],
		],
		"photos": [0.4, 1.0, 1.6, 2.2, 2.8, 4.0],
	},
	"visee": {
		"description": "Tir avec le regard à 0°, +10° puis -10° : trajectoire courbe et viseur.",
		"duree": 2.0,
		"etapes": [
			[0.1, "appui", "shoot_main"],
			[0.1, "regard", 0.0],
			[0.7, "regard", 10.0],
			[1.3, "regard", -10.0],
		],
		"photos": [0.6, 1.2, 1.9],
	},
	"vagues": {
		"description": "Vraies vagues de Mêlée : le joueur reste sur place, vise le plus proche et tire.",
		"vagues": true,
		"duree": 20.0,
		"etapes": [
			[0.1, "viser", true],
			[0.5, "appui", "shoot_main"],
		],
		"photos": [2.0, 6.0, 10.0, 13.0, 16.0, 19.5],
	},
	"melee": {
		"description": "Vague 1 sans tirer : les Mêlée arrivent, s'annoncent (lueur) et chargent le joueur.",
		"vagues": true,
		"duree": 12.0,
		"etapes": [
			[0.1, "viser", true],
		],
		"photos": [7.0, 8.0, 9.0, 9.5, 10.0, 11.5],
	},
	"base": {
		"description": "Vraies vagues avec la base : le robot, immobile et dos à la base, ne tire pas ; les Mêlée attaquent les objectifs (HUD, flèche d'alerte).",
		"vagues": true,
		"objectifs": true,
		"duree": 30.0,
		"etapes": [
			[0.1, "rotation", 90.0],
			[2.0, "rotation", 0.0],
		],
		"photos": [6.0, 10.0, 14.0, 18.0, 24.0, 29.5],
	},
	"fin": {
		"description": "Écran de fin : la base est détruite d'un coup à 1 s (défaite).",
		"objectifs": true,
		"duree": 3.0,
		"etapes": [
			[1.0, "detruire", "base"],
		],
		"photos": [0.5, 1.5, 2.9],
	},
	"distance": {
		"description": "Tireur (bleu, 30 m), Spray (violet, 16 m à gauche) et AOE (orange, 22 m à droite) face au robot immobile : annonces, projectiles rouges, gerbe, zone au sol.",
		"ennemis": [
			["res://scenes/enemy_tireur.tscn", 30.0, 0.0],
			["res://scenes/enemy_spray.tscn", 16.0, -6.0],
			["res://scenes/enemy_aoe.tscn", 22.0, 7.0],
		],
		"duree": 6.0,
		"etapes": [],
		"photos": [0.5, 1.5, 2.2, 2.8, 3.6, 5.5],
	},
	"equipement": {
		"description": "Panneau d'équipement avant la partie : choix de la trace brûlante (touche 2), lancement, puis F au volant.",
		"equipement": true,
		"duree": 3.0,
		"etapes": [
			[0.6, "equipement", "TraceBrulante"],
			[1.0, "equipement", "lancer"],
			[1.1, "appui", "forward"],
			[1.2, "appui", "burn_trail"],
			[1.25, "relache", "burn_trail"],
			[1.3, "appui", "shield"],
			[1.35, "relache", "shield"],
		],
		"photos": [0.4, 0.8, 2.5],
	},
	"minicarte": {
		"description": "Mini-carte en bas à droite : la lune en petit globe qui tourne avec le robot (avant en haut, cône = champ de la caméra), ennemis en points de la couleur de leur type, Accélérateur en losange, objectifs en carrés ; un paquet de 4 ennemis derrière à droite = un seul point plus gros (sans chiffre) ; cercle rouge autour du robot quand un ennemi est à moins de 12 m ; le robot tourne sur lui-même à partir de 1,2 s.",
		"structures": [
			["res://scenes/structure_acceleration.tscn", -25.0, -12.0],
		],
		"ennemis": [
			["res://scenes/enemy_melee.tscn", -18.0, 4.0],
			["res://scenes/enemy_tireur.tscn", 3.0, 28.0],
			["res://scenes/enemy_spray.tscn", 5.0, -32.0],
			["res://scenes/enemy_aoe.tscn", 70.0, 6.0],
			["res://scenes/enemy_melee.tscn", 14.0, 2.0],
			["res://scenes/enemy_melee.tscn", -34.0, 18.0],
			["res://scenes/enemy_melee.tscn", -36.0, 21.0],
			["res://scenes/enemy_melee.tscn", -33.0, 22.0],
			["res://scenes/enemy_spray.tscn", -37.0, 17.0],
		],
		"duree": 3.4,
		"etapes": [
			[1.2, "rotation", 90.0],
			[3.2, "rotation", 0.0],
		],
		"photos": [0.5, 1.1, 1.7, 2.3, 2.9, 3.3],
	},
	"structures": {
		"description": "Structures ennemies : Générateur de bouclier (bleu), Accélérateur (orange) et Nid (violet) tombent du ciel, buffent les ennemis proches (rayons, bulles, anneaux), le Nid pond des larves ; destruction à 3,4 s.",
		"structures": [
			["res://scenes/structure_bouclier.tscn", 17.0, -7.0],
			["res://scenes/structure_acceleration.tscn", 18.0, 7.0],
			["res://scenes/structure_nid.tscn", 21.0, 0.5],
		],
		"ennemis": [
			["res://scenes/enemy_tireur.tscn", 21.0, -10.0],
			["res://scenes/enemy_spray.tscn", 22.0, -5.0],
			["res://scenes/enemy_tireur.tscn", 22.0, 11.0],
			["res://scenes/enemy_melee.tscn", 26.0, 7.0],
		],
		"duree": 4.6,
		"etapes": [
			[3.4, "detruire", "structures"],
		],
		"photos": [0.45, 1.1, 1.6, 2.9, 3.55, 4.3],
	},
	"pouvoirs": {
		"description": "Trace brûlante (F) en roulant, sprint offensif à travers un Mêlée, puis (jauge remplie à 2,55 s) bouclier (E) contre les tirs d'un Tireur.",
		"ennemis": [
			["res://scenes/enemy_melee.tscn", 24.0, 0.5],
			["res://scenes/enemy_tireur.tscn", 22.0, -9.0],
		],
		"duree": 5.5,
		"etapes": [
			[0.2, "appui", "forward"],
			[0.3, "appui", "burn_trail"],
			[0.35, "relache", "burn_trail"],
			[0.6, "appui", "sprint"],
			[0.65, "relache", "sprint"],
			[2.55, "energie", 1.0],
			[2.6, "appui", "shield"],
			[2.65, "relache", "shield"],
			[3.0, "relache", "forward"],
		],
		"photos": [0.5, 0.72, 1.2, 2.2, 3.0, 4.5],
	},
	"virage": {
		"description": "Sprint en tournant : la caméra suit-elle dans le virage ?",
		"duree": 2.6,
		"etapes": [
			[0.2, "appui", "forward"],
			[0.8, "rotation", 90.0],
			[1.0, "appui", "sprint"],
			[1.05, "relache", "sprint"],
			[2.0, "rotation", 0.0],
		],
		"photos": [0.9, 1.15, 1.4, 1.7, 2.0, 2.5],
	},
}
