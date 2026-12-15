# Protocole de test

But : vérifier une feature sans jouer, et donner un résultat lisible sur un
téléphone (rapport texte et planches de photos).

## Lancer

```bash
bash tools/protocole.sh                  # tout : démarrage, tests, mesures, captures (~4 min)
bash tools/protocole.sh tests            # démarrage + tests automatiques (~30 s, sans fenêtre)
bash tools/protocole.sh capture sprint   # une ou plusieurs captures (ouvre une fenêtre ~5 s)
bash tools/protocole.sh mesures          # mesures chiffrées (caméra, envol au sprint)
```

Pour jouer soi-même (test à la main) : `bash tools/jouer.sh` lance le jeu sur l'écran
Philips (écran 1, à droite) ; `ECRAN=0 bash tools/jouer.sh` sur l'écran principal.
Les fenêtres des captures s'ouvrent aussi sur l'écran `ECRAN` (1 par défaut).

Code de sortie 0 = tout est bon. Résultats dans `rapports/` (non versionné) :

| Fichier | Contenu |
|---|---|
| `rapports/rapport.md` | Bilan : commit testé, tests ok / échec, mesures, valeurs à chaque photo |
| `rapports/captures/<scénario>.png` | Planche de photos du scénario ; chaque photo porte l'instant, la vitesse, au sol / en l'air, le retard caméra, les PV et le nombre d'ennemis |
| `rapports/logs/*.txt` | Sortie complète de Godot pour chaque étape |

## Les quatre niveaux

1. **Démarrage** : la scène principale tourne 5 s sans erreur de script.
2. **Tests automatiques** (`tools/tests/test_*.tscn`, sans fenêtre) : vérifications
   qui passent ou échouent. Un nouveau `test_*.tscn` est pris en compte tout seul.
3. **Mesures** (`tools/tests/mesure_*.tscn`) : chiffres à comparer aux valeurs
   visées dans `conception.md` (retard et retour de la caméra, envol au sprint).
4. **Captures** (`tools/capture/scenarios.gd`) : scénarios joués sans clavier,
   photographiés à des instants choisis. Pour juger ce qui ne se mesure pas bien
   (lisibilité, cadrage, sensation).

## Tester une nouvelle feature

1. Ajouter des vérifications dans un `tools/tests/test_*.gd` (ou en créer un,
   avec sa scène `.tscn`) : ce qui doit être vrai, avec un message clair.
2. Ajouter un scénario dans `tools/capture/scenarios.gd` : touches à des
   instants, rotation, regard, et instants des photos.
   Par défaut, tests et scénarios tournent **sans vagues**, avec 3 cibles errantes
   (`tools/tests/banc.gd`) ; un scénario avec `"vagues": true` joue les vraies vagues
   (voir les scénarios « vagues » et « melee »).
   Par défaut aussi, les objectifs à protéger sont retirés (les ennemis visent alors
   le joueur, et la partie ne peut pas être perdue par la base) ; un scénario avec
   `"objectifs": true` les garde (voir « base » et « fin »), comme
   `BANC.prepare(main, cibles, true)` dans un test. La commande `"detruire"`
   (`"base"` ou `"robot"`) termine la partie d'un coup. La fin de partie ne met
   jamais le jeu en pause pendant les tests.
   La clé `"ennemis"` pose des ennemis choisis face au robot au départ
   (`[scène, distance devant, décalage à droite]`, voir « distance »).
   Le panneau d'équipement est retiré aussi (pas de pause au départ, les trois
   pouvoirs actifs) ; un scénario avec `"equipement": true` le garde, et la commande
   `"equipement"` choisit une carte puis `"lancer"` (voir « equipement »), comme
   `BANC.prepare(main, cibles, objectifs, true)` dans un test. La commande
   `"energie"` remplit la jauge (voir « pouvoirs »).
   La clé `"structures"` fait tomber des structures ennemies devant le robot (même format
   que `"ennemis"`), et `"detruire"` `"structures"` les détruit (voir « structures »).
3. `bash tools/protocole.sh` puis lire `rapports/rapport.md` et les planches.
4. Après chaque commit : envoyer le rapport et les planches utiles sur le
   téléphone, et mettre à jour le sheet GA_tasks.

## Limites

- Les captures ouvrent une vraie fenêtre (rendu Vulkan) : il faut un écran
  allumé sur le PC. Les tests et mesures tournent sans fenêtre.
- La fenêtre des captures s'affiche mais **ne prend pas le focus** : pendant les
  captures, le protocole pose un `override.cfg` (`window/size/no_focus=true`) à côté
  de `project.godot`, et le retire à la fin, même en cas d'interruption. On peut donc
  continuer à taper dans un autre logiciel. Ce fichier est ignoré par git. Si un
  `override.cfg` existe déjà, le protocole n'y touche pas. Pendant les captures
  (~2 min), un jeu lancé depuis l'éditeur ne pourrait pas non plus prendre le focus.
  Les scénarios ne capturent pas la souris.
- `--fixed-fps 60` et une graine de hasard fixe (`seed(1)`) rendent les scénarios
  reproductibles : mêmes points d'apparition et mêmes vitesses d'ennemis à chaque fois.
- Les planches ne remplacent pas une partie jouée : elles montrent des instants,
  pas la sensation en continu.
