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
