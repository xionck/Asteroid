# GunningAsteroid — Document de conception technique

> Document de référence pour le développement (humain et Claude).
> **Décidé** = validé par l'équipe. **Proposé** = piste par défaut, à confirmer.
> **Question** = rien n'est tranché, demander avant d'implémenter.
> À mettre à jour à chaque décision importante.

---

## 1. Vision

Shoot them up en 3D à la troisième personne sur une petite lune sphérique. Le joueur
pilote un robot de combat modulaire et défend des objectifs contre des vagues d'aliens.

**Fantasme du joueur : être une machine à tuer hyper puissante.** Il est plus fort que
chaque ennemi pris seul ; c'est le nombre, les synergies (structures de buff) et la
pression sur les objectifs qui créent la difficulté.

### Piliers (arbitrent toute décision)

1. **Nerveux et juteux** : chaque action répond tout de suite et se voit, s'entend, se sent
   (recul, flash, secousse, particules, hit-stop).
2. **Puissance du joueur** : ennemis nombreux mais fragiles, pouvoirs spectaculaires,
   dégâts lisibles. On ne punit pas le joueur par des contrôles lents.
3. **Lisibilité** : en pleine mêlée, on doit identifier d'un coup d'œil le type d'ennemi,
   l'attaque qui arrive et l'objectif menacé.
4. **Le robot est le build** : changer une pièce change la façon de jouer, pas seulement
   des chiffres.

---

## 2. Boucle de jeu

```
Préparation (choix du robot / pièces)
  → Vague N : les ennemis apparaissent et visent les objectifs ou le joueur
  → Le joueur tue, protège, détruit les structures ennemies
  → Fin de vague : court répit (réparer, récupérer, changer de pièce ?)
  → Vague N+1, plus dense ou nouveaux types… toutes les X vagues : Boss ?
Défaite : tous les objectifs détruits **ou** le joueur mort (**Décidé** : la mort du
joueur met fin à la partie, pas de réapparition).
Victoire : survivre à la dernière vague / tuer le boss.
```

### Objectifs à protéger — **Décidé** (principe), **Fait** (étape 3), valeurs **Proposé**

- Bâtiments de la base lunaire déjà présents (`module_habitat`, `dome`, `tour_antenne`,
  `panneau_solaire`…) : certains deviennent des **objectifs** avec des PV.
- Les ennemis choisissent une cible : objectif le plus proche, ou le joueur s'il est
  proche et les gêne (agro).
- Indicateur HUD : PV de chaque objectif + flèche ou marqueur à l'écran quand l'un d'eux
  est attaqué hors champ.
- **Fait** : `scenes/objective.tscn` + `scripts/objective.gd` (nœuds `Objectifs/…` de
  `main.tscn`). Chaque objectif s'accroche à un bâtiment de `decor.tscn` (généré par
  `props.py`, donc jamais modifié à la main), se place dessus et règle sa Hurtbox
  (couche objectifs) à sa taille. Les balles du joueur ne le touchent pas. Touché, il
  s'éclaire en rouge ; détruit, il s'assombrit et ne reçoit plus de coups.
- **Proposé** (valeurs d'essai) : 3 objectifs, **Habitat**, **Dôme** et **Antenne**,
  300 PV chacun (30 frappes de Mêlée).
- **Ciblage — Fait** (`enemy_base.gd`, valeurs dans `EnemyData`), dans l'ordre :
  1. le joueur qui l'a touché il y a moins de 5 s (`aggro_time`) ;
  2. un joueur à moins de 12 m (`aggro_range`) ;
  3. sinon l'objectif intact le plus proche (distance mesurée au bord du bâtiment).
  Pendant l'approche, il réévalue sa cible toutes les 0,5 s. Contre un bâtiment, chaque
  Mêlée vise un point du bord tiré à ±70° de son côté d'arrivée : ils se répartissent
  autour au lieu de faire la queue derrière le premier.
- **HUD — Fait** (`objectives_hud.gd`) : en haut à droite, nom et barre de PV de chaque
  objectif (clignote en rouge 2,5 s après un coup, « détruit » ensuite) ; flèche rouge
  au bord de l'écran vers un objectif attaqué hors champ. Barre de vie du robot en bas
  à gauche, au-dessus de l'énergie (`hp_bar.gd`).
- Les points d'apparition à moins de 25 m d'un objectif ne sont pas utilisés.

### Fin de partie — **Fait** (étape 3)

`scripts/game_state.gd`, nœud `GameState` de `main.tscn` (groupe `game_state`) :

- **Victoire** : la dernière vague est repoussée.
- **Défaite** : le robot meurt, ou tous les objectifs sont détruits.
- À la fin, plus aucune vague ne part ; l'écran de fin (`end_screen.gd`) affiche
  « VICTOIRE » ou « DÉFAITE », la raison, et « Rejouer » (bouton, Entrée ou R : la
  scène est rechargée). Le jeu se met en pause 2 s après.
- **Décidé** : un nœud du niveau plutôt qu'un autoload (comme prévu au §10) : son état
  repart de zéro quand on rejoue, et les scènes de test sans partie n'en ont pas.

### Vagues — **Décidé**

- Pilotées par des données : une ressource `WaveData` (.tres) par vague, qui liste des
  groupes `{type d'ennemi, nombre, point d'apparition, délai}`.
- Points d'apparition : marqueurs (`Marker3D`, groupe `spawn_points`) posés sur la lune,
  hors des cratères jouables (réutiliser `lune_craters.json` comme dans `props.py`).
- Montée en difficulté : nombre, mélange des types, structures de buff, élites.
- **Fait** (étape 2) : `scripts/wave_manager.gd` (nœud `WaveManager` de `main.tscn`), ressources
  `WaveData` / `WaveGroup` dans `data/vagues/`. 16 points d'apparition hors cratères
  (`SpawnPoints`) ; un groupe sort d'un point tiré parmi les 3 plus proches du joueur à
  plus de 40 m (en éventail de 3 m). La vague finit quand tous ses ennemis sont morts,
  puis répit. HUD en haut : « Vague 2 / 3 — 5 ennemis », compte à rebours du répit.
- **Proposé** (valeurs d'essai) : 3 vagues — 4 Mêlée ; 7 Mêlée + 2 Tireurs + 1 Générateur
  de bouclier (à 5 s) ; 10 Mêlée + 2 Tireurs + 2 Spray + 1 AOE + 1 Accélérateur (à 3 s) + 1 Nid
  (à 9 s). Les structures tombent près de la base (§5) et comptent dans la vague, comme les
  larves d'un Nid : la vague ne finit pas tant qu'il en reste. Première après 3 s,
  répit 5 s. Après la dernière : victoire (voir Fin de partie).

---

## 3. Contrôles et game feel

### Existant (branche `feature/controller`)

| Élément | Où | Paramètres clés |
|---|---|---|
| Gravité vers le centre de la lune, marche sur la sphère ; renforcée à grande vitesse (compense la courbure + `sprint_extra_gravity`) pour ne pas s'envoler au sprint | `scripts/planet_walker.gd` `_get_gravity()`, redéfinie dans `player.gd` | `gravity_strength` 20, `move_speed` 9,2 (réglé dans `player.tscn`), `strafe_speed` 6, `sprint_extra_gravity` 20 |
| Inertie (accélération, freinage, contrôle en l'air) | `planet_walker.gd` | `acceleration` 20, `deceleration` 25, `air_control` 0.4 |
| Élan sur les rebords (on décolle en haut d'une pente) | `planet_walker.gd` | `slope_launch` 1.0 |
| Visuel qui épouse la pente | `planet_walker.gd` | `slope_footprint`, `slope_max_tilt_deg` |
| Saut, sprint, tir principal en rafale, tir secondaire en éventail | `scripts/player.gd` | `jump_speed` 10, `sprint_multiplier` 2,5 (avant 5), `sprint_duration` 0.3 s, `sprint_end_brake_time` 0.25 s |
| Barre d'énergie du sprint, en bas à gauche : un trait marque le seuil d'un sprint, clignote en rouge si un sprint est refusé | `scripts/energy_bar.gd` (nœud `HUD/Energie` du joueur) | `sprint_energy_cost` 0.5, `sprint_recharge_time` 20 s (dans `player.gd`) |
| Visée : le regard haut / bas règle l'angle de tir (0 = balle à hauteur constante) ; le viseur s'affiche où la trajectoire courbe touche (tracée depuis l'axe du robot), les balles des deux bras convergent sur ce point, bras qui suivent | `player.gd` `_update_aim()`, `_trace_shot()` | `aim_look_gain`, `aim_min_deg`/`aim_max_deg`, `aim_converge_min_distance` 3 |
| Caméra élastique : souple pendant le sprint (retard ~2 m depuis le sprint à 23 m/s, ~6 m à 46 m/s), puis retour en douceur derrière le robot en ~0,35 s : la raideur remonte en courbe en S sur `camera_return_time`, amortissement critique (aucun rebond), amortissement relatif au joueur. La caméra ne va jamais plus vite que le robot et ne dépasse pas sa place (avant : pointe à 98 m/s, dépassement de 0,9 m et à-coups à ~1 200 m/s² au retour ; puis ≤ 43 m/s et ~150 m/s² ; depuis le sprint à 23 m/s : ≤ 22 m/s et ~55 m/s², vérifié par `test_sprint`). Placée haut pour voir l'horizon au-dessus du robot | `player.gd` `_update_camera()` | `camera_sprint_stiffness` 2, `camera_damping` 1, `camera_return_time` 0,5 s, `camera_max_lag` 8 |
| Balles qui suivent la courbure | `scripts/bullet.gd` | `speed` 30, `lifetime` 2 |
| **Mini-carte** (**Fait**, demandée le 15/12/2026 « à la Outer Wilds ») : en bas à droite, la lune en petit globe (100 px de rayon) qui tourne avec le robot. Vue de dessus, un peu devant lui (20°) : le robot est sous le centre, son avant vers le haut, un cône clair montre le champ de la caméra. Dessus, à leur vraie place : ennemis en points de la couleur de leur type, structures ennemies en losanges, objectifs de la base en carrés (blancs, rouges quand ils sont attaqués, gris détruits). Grille fixée à la lune (méridiens, parallèles tous les 30°) : elle défile quand on avance ou tourne. La face cachée ne s'affiche pas ; un point s'estompe en passant le bord du globe (rien n'apparaît d'un coup). Échelle : ~1 px par m près du robot (lune de 79 m de rayon), assez pour voir d'où viennent les vagues (à 40 m et plus). **Paquets** (demandé le 15/12/2026) : les ennemis proches entre eux s'agglomèrent en un seul point, plus gros (surface ∝ nombre, 2 fois plus large pour 4 ennemis), de la couleur du type le plus nombreux ; **sans chiffre** (décidé le 15/12/2026 : « laissons au joueur le plaisir d'extrapoler en fonction de la taille du point ») ; stable comme demandé pour les repères : un ennemi rejoint un paquet à 6 m de son centre et ne le quitte qu'à plus de 12 m du centre des autres. **Danger** (demandé le 15/12/2026) : un ennemi à moins de 12 m du robot entoure sa flèche d'un cercle rouge qui pulse (la zone des 12 m à l'échelle du globe), éteint seulement au-delà de 15 m (pas de clignotement), dessiné sous les points d'ennemis pour voir ceux qui sont tout près | `scripts/minimap.gd` (nœud `HUD/MiniCarte` du joueur), `test_minimap` | `radius` 100 px, `tilt_deg` 20, `grid_step_deg` 30, `rim_fade` 0,15, `join_radius` 6 m, `leave_radius` 12 m, `danger_radius` 12 m (+ 3 m pour s'éteindre) |
| ~~Repères des ennemis au bord de l'écran~~ (**Abandonné** le 15/12/2026 en jouant : « pas fan », remplacés par la mini-carte) : flèches au bord de l'écran ou sur l'horizon vers les ennemis qu'on ne voit pas, groupées par paquets avec hystérésis (6 m pour entrer, 12 m pour sortir) et délai de 0,3 s. Deux retours avant l'abandon : en haut de l'écran on croyait les ennemis derrière ; les flèches changeaient au moindre mouvement | ancien `scripts/enemy_markers.gd` (supprimé, voir les commits 514c5ae à 75e5c48) | — |

Commandes : ZQSD / WASD (touches physiques), Espace saut, Shift sprint, clic gauche/droit
tir, souris pour tourner et viser, E bouclier, F trace brûlante (selon le pouvoir
équipé, §4). Panneau d'équipement : 1 / 2 / 3 ou clic, Entrée pour lancer.

### Cible : « juteux » — **Proposé**

Chaque item est petit et isolé ; à ajouter progressivement :

- **Tir** : recul visuel de l'arme, flash au canon (`Muzzle`), légère secousse caméra,
  douille / étincelles.
- **Impact** : hit-flash blanc de l'ennemi (1–2 frames), nombre de dégâts optionnel,
  particules à la couleur de l'ennemi.
- **Mort ennemie** : explosion, débris, **hit-stop** de 30–60 ms sur les gros kills,
  slow-motion très court sur le dernier ennemi d'une vague.
- **Déplacement** : traînée / poussière au sprint, atterrissage avec squash et nuage de
  poussière, FOV qui s'élargit au sprint.
- **Son** : chaque action a un son ; superposer les variantes pour éviter la répétition.
- Centraliser la secousse caméra dans une fonction `add_trauma(amount)` sur le joueur.

---

## 4. Pouvoirs — **Décidé** (liste), valeurs **Proposé**

| Pouvoir | Effet | Pistes de réglage |
|---|---|---|
| **Sprint** (**Décidé** : élan court + barre d'énergie) | Vitesse de marche × 2,5 (23 m/s) atteinte immédiatement, pendant 0,3 s par appui : **~10 m par sprint** (**Décidé** le 15/12/2026 en jouant : « envoie trop loin, réduire de moitié » ; avant × 5, 46 m/s, 20,8 m mesurés) ; seul l'appui compte (relâcher ou garder la touche ne change rien), il faut réappuyer pour relancer. **Freinage net** à la fin : retour à la marche en 0,25 s, même en l'air (sans lui, le robot décollé par le relief glissait plus de 3 s et 95 m par appui). **Barre d'énergie** : un sprint coûte 50 %, la barre se remplit de 0 à 100 % en 20 s (donc un sprint toutes les 10 s, ou deux d'affilée barre pleine) ; sans assez d'énergie ou sans direction, l'appui ne fait rien | Recharge plus rapide à l'arrêt ? Retour visuel (FOV, poussière, son) |
| **Bouclier** (**Décidé** : bulle qui repousse ; **Fait**) | Touche E. Une bulle (rayon 2,4 m) pendant 2,5 s : le robot ne prend aucun dégât (charges, projectiles, zones AOE), les projectiles ennemis qui y entrent sont détruits, les ennemis qui la touchent sont repoussés à 14 m/s. Clignote pendant sa dernière demi-seconde | Coût 40 % ; rayon, durée, force de la poussée (`ability_shield.gd`) |
| **Trace brûlante** (**Décidé** : touche à part ; **Fait**) | Touche F. Pendant 3 s, le robot laisse une flamme au sol tous les mètres ; chaque flamme brûle 2,5 s. Un ennemi dessus perd 4 PV/s (par paliers de 0,25 s, sans cumul) et se tourne vers le robot (agro). La traînée reste où elle a été posée | Coût 35 % ; espacement, durée de vie, dégâts (`ability_trail.gd`, `burn_trail.gd`) |
| **Sprint offensif** (**Décidé** : c'est le « sprint amélioré » de la feuille de route ; **Fait**) | Pendant le sprint (et son freinage), le robot traverse les ennemis au lieu de s'y cogner ; chacun prend 3 dégâts une fois par sprint (un Mêlée en meurt) et est éjecté sur le côté à 14 m/s. Pas de touche ni de coût en plus : c'est le sprint | Dégâts, largeur du passage (2 m à plat), éjection (`sprint_impact.gd`) |

**Décidé** (15/12/2026) — **énergie commune** : tous les pouvoirs puisent dans la même
jauge que le sprint (la barre d'énergie actuelle, `energy` dans `player.gd`). Chaque
pouvoir a un coût (`energy_cost`) ; sans assez d'énergie, l'appui ne fait rien (comme
le sprint). Choisir un pouvoir, c'est donc renoncer à un sprint : les coûts et la
vitesse de recharge règlent l'équilibre. Les durées et recharges des « Pistes de
réglage » ci-dessus deviennent des coûts en énergie.

**Fait** (étape 5) — implémentation : jauge `scripts/energy.gd` (`Energy`, nœud `Energie` du
joueur : `value`, `recharge_time` 20 s, `try_spend(cost)`, signal `refused`) ; base
`scripts/ability.gd` (`Ability` : `action`, `energy_cost`, `duration`, `enabled`, signaux
`activated` / `ended`) ; un nœud par pouvoir sous `Player/Pouvoirs` (`Bouclier`,
`TraceBrulante`, `SprintOffensif`). La barre d'énergie (`energy_bar.gd`) marque le coût
de chaque pouvoir équipé et rappelle les touches dessous (surlignée pendant l'effet).
Vérifié par `tools/tests/test_pouvoirs.tscn` et la capture « pouvoirs ».
Plus tard : les pièces du robot pourront ajouter, remplacer ou modifier un pouvoir (§7).

### Équipement avant la partie — **Décidé** (15/12/2026), **Fait**

Avant chaque partie, un panneau (`scripts/loadout_panel.gd`, nœud `HUDEquipement/Equipement`
de `main.tscn`) met le jeu en pause et propose trois cartes : **Bouclier**, **Trace
brûlante**, **Sprint offensif**. Le joueur en choisit **un seul** pour toute la partie
(clic ou 1 / 2 / 3, puis « Lancer la partie » ou Entrée) ; les deux autres sont désactivés.
Le sprint de base reste toujours disponible. Après « Rejouer », le panneau revient avec
le dernier choix déjà sélectionné.

```mermaid
stateDiagram-v2
    state "ÉQUIPEMENT<br/>jeu en pause, choix d'un pouvoir" as Equipement
    state "PARTIE<br/>vagues, sprint + le pouvoir choisi" as Partie
    state "FIN<br/>victoire ou défaite" as Fin
    [*] --> Equipement
    Equipement --> Partie : Lancer la partie (Entrée)
    Partie --> Fin : dernière vague, base détruite ou robot mort
    Fin --> Equipement : Rejouer (dernier choix présélectionné)
```

---

## 5. Ennemis — aliens

### Règles communes

- Tous héritent de `PlanetWalker` (marche sur la lune gratuite) via un script de base
  `enemy_base.gd` : PV, cible actuelle, réception de dégâts, mort, buffs reçus.
- Comportement en petite **machine à états** : `CHERCHE_CIBLE → APPROCHE → ATTAQUE →
  (RECUPERE)`. L'attaque est toujours **annoncée** (télégraphe : lueur, son, pose) avant
  d'infliger des dégâts.
- Statistiques dans une ressource `EnemyData` (.tres) : PV, vitesse, dégâts, portée,
  cadence, score, couleur d'identification.
- Silhouette et couleur propres à chaque type (lisibilité, pilier 3).

#### Diagramme — choix de la cible (tous les ennemis, `EnemyBase.find_target`)

Fait en sortant de `CHERCHE_CIBLE`, puis toutes les 0,5 s pendant l'approche.
Valeurs d'agro par type : Mêlée 12 m, Tireur 15 m, Spray 12 m, AOE 5 m.

```mermaid
flowchart TD
    A([Choisir une cible]) --> B{"Un joueur l'a touché<br/>il y a moins de aggro_time ?<br/>(5 s, AOE 3 s)"}
    B -- oui --> J1[Ce joueur]
    B -- non --> C{"Un joueur vivant<br/>à moins de aggro_range ?"}
    C -- oui --> J2[Le joueur le plus proche]
    C -- non --> D{"Reste-t-il un objectif intact ?"}
    D -- oui --> O["L'objectif le plus proche<br/>(distance au bord du bâtiment)"]
    D -- non --> J3["Le joueur le plus proche<br/>(scènes de test sans base)"]
```

### Les 4 types — **Décidé**

| Type | Rôle | Attaque | Contre-jeu |
|---|---|---|---|
| **Mêlée** | Nombreux, rapides, fragiles ; pression constante | Charge puis frappe au contact | Strafe, tir en rafale, trace brûlante |
| **Tireur** (shoot) | Distance moyenne, reste à portée | Projectiles lents et visibles, un à la fois | Esquive latérale, bouclier |
| **Spray** | Contrôle de zone devant lui | Gerbe de projectiles en éventail ou cône (acide ?) | Le contourner, l'attaquer de côté |
| **AOE** | Lent, résistant, menace les objectifs | Zone marquée au sol qui explose après un délai | Sortir de la zone, le tuer en priorité |

### Mêlée — **Fait** (étape 2), valeurs **Proposé**

`scenes/enemy_melee.tscn`, `scripts/enemy_melee.gd`, stats dans `data/ennemis/melee.tres`.
Forme provisoire : corps vert acide aplati et deux pinces violettes (primitives Godot).

| Phase | Comportement | Valeurs |
|---|---|---|
| Approche | Court vers sa cible (objectif ou joueur, voir §2 Ciblage) ; bloqué par un rocher ou un bâtiment, il longe l'obstacle du côté de sa cible jusqu'à ce que le chemin soit libre sur 6 m | 10 m/s ±10 % par ennemi, rotation 3 rad/s |
| Annonce (télégraphe) | À 8 m, s'arrête, gonfle (×1,2) et clignote en blanc ; vise le joueur pendant la première moitié, puis sa direction se fige | 0,5 s |
| Charge | Bond en ligne droite ; frappe une fois au contact (centres à moins de 1,8 m) | 20 m/s, 0,6 s max, 10 dégâts |
| Récupère | Après la charge, touchée ou ratée : ne marche ni n'attaque, le moment de le punir. Il s'écarte seulement d'un joueur trop proche (sans se retourner), pour ne pas rester collé au robot ni lui boucher la vue | 3 s (`recover_time`) ; écart jusqu'à 3,5 m à plat (`recover_clear_distance`) à 5 m/s |
| Entre deux attaques | Au moins 6 s depuis le début de la charge. Après les 3 s d'immobilité, il recule (face à sa cible, à mi-vitesse) jusqu'à 7 m, puis attend à moins de 8 m. **Passage libre** : de la fin de sa charge jusqu'à ce qu'il puisse réattaquer, les autres ennemis le traversent (il ne bloque plus ceux qui ont une attaque prête) ; le joueur, les murs et les balles le touchent toujours | 6 s (`attack_cooldown`), recul 7 m (`retreat_distance`) à 50 % (`retreat_speed_ratio`) |

PV 3 (3 balles du tir principal). Esquive : un pas de côté pendant la seconde
moitié de l'annonce (vérifié par `test_vagues`).

#### Diagramme — états du Mêlée (`enemy_melee.gd`)

```mermaid
stateDiagram-v2
    state "CHERCHE_CIBLE" as Cherche
    state "APPROCHE<br/>court vers la cible, contourne les murs,<br/>s'écarte des autres si son attaque est prête" as Approche
    state "ANNONCE (0,5 s)<br/>s'arrête, gonfle, clignote<br/>visée figée à mi-annonce" as Annonce
    state "CHARGE (0,6 s max)<br/>bond droit à 20 m/s<br/>10 dégâts au contact" as Charge
    state "RECUPERE (3 s)<br/>immobile, s'écarte du robot<br/>le moment de le punir" as Recupere

    [*] --> Cherche
    Cherche --> Approche : cible trouvée
    Approche --> Cherche : cible morte ou détruite
    Approche --> Annonce : attaque prête, à 8 m ou moins, face à la cible (25°)
    Annonce --> Charge : fin de l'annonce
    Charge --> Recupere : frappe, ou 0,6 s écoulées
    Recupere --> Cherche : 3 s écoulées
```

« Attaque prête » = 6 s depuis le début de la charge précédente. Entre-temps
(revenu en `APPROCHE`), il recule jusqu'à 7 m puis attend à 8 m, et il est en
**passage libre** :

```mermaid
gantt
    title Une attaque de Mêlée (secondes depuis le début de l'annonce)
    dateFormat x
    axisFormat %S s
    tickInterval 1second
    section État
    Annonce 0,5 s                 : 0, 500
    Charge (0,6 s max)            : 500, 1100
    Récupère 3 s (immobile)       : 1100, 4100
    Recule à 7 m puis attend      : 4100, 6500
    Attaque prête                 : milestone, 6500, 6500
    section Collisions
    Bloque les autres ennemis     : 0, 1100
    Passage libre (traversé)      : 1100, 6500
```

Ici la charge dure tout son temps (ratée) ; une charge qui touche s'arrête plus tôt
et tout le reste avance d'autant. L'attaque est de nouveau prête 6 s après le début
de la charge.

~~À revoir : plusieurs Mêlée prêts à frapper se suivaient en file devant le robot.~~
**Fait** : ils s'écartent (voir « Écartement » plus bas).

La cible errante `enemy.tscn` (`enemy.gd`) ne fait plus partie du jeu : elle sert
de cible mobile aux tests et mesures (`tools/tests/banc.gd`).

**Décidé** : les projectiles ennemis suivent la courbure de la lune, comme `bullet.gd` ;
on réutilise le même script avec un `shooter` et une couche de collision différents.


### Ennemis à distance — **Fait** (étape 4), valeurs **Proposé**

Base commune `scripts/enemy_ranged.gd` (`EnemyRanged`, hérite d'`EnemyBase`) :
`CHERCHE_CIBLE → APPROCHE → ANNONCE → ATTAQUE → RECUPERE`. Il marche jusqu'à sa
portée (`attack_range`), recule sous `min_range`, s'écarte des autres ennemis et
n'attaque qu'avec une ligne de tir dégagée (sinon il avance et contourne). L'annonce
le fait clignoter ; sa visée suit la cible pendant la première moitié puis se fige.
Projectiles ennemis : `scenes/enemy_bullet.tscn` (même `bullet.gd` que le joueur,
couche projectiles ennemis, rouge-rose émissif) ; ils suivent la courbure et
montent ou descendent juste assez pour arriver à la hauteur de la cible ; ils
touchent le joueur et les objectifs. Pas d'anticipation : bouger suffit à esquiver.

| Type | Forme provisoire | PV | Vitesse | Portée | Annonce | Attaque | Entre deux attaques |
|---|---|---|---|---|---|---|---|
| **Tireur** (`enemy_tireur`) | capsule bleue debout + canon | 4 | 7 m/s | tire entre 12 et 20 m | 0,6 s | 1 projectile, 15 m/s, 8 dégâts, portée 30 m | 2,5 s |
| **Spray** (`enemy_spray`) | dôme violet aplati + buse | 6 | 6 m/s, tourne lentement (1,5 rad/s) | jusqu'à 9 m | 0,8 s | 3 salves de 5 projectiles en éventail de 50°, 12 m/s, 3 dégâts, portée 13 m ; ne tourne pas pendant la gerbe | 3,5 s |
| **AOE** (`enemy_aoe`) | grosse boule orange + mortier | 15 | 4 m/s | jusqu'à 16 m, sans ligne de tir | 0,8 s | zone de 4 m de rayon au sol sur la cible (`scenes/aoe_zone.tscn`), explose 1,5 s après : 25 dégâts au joueur et aux objectifs dedans | 6 s |

- Agro (§2) : Tireur 15 m, Spray 12 m, AOE 5 m seulement (il vise surtout la base).
- La zone AOE ne passe pas par une Area3D : à l'explosion, elle mesure la distance
  aux joueurs et au bord des objectifs. La couche `zones` reste libre pour les auras.
- Vérifié par `tools/tests/test_ennemis.tscn` (22 vérifications : distance de tir,
  dégâts, esquive, recul, mur, gerbe, flanc, objectifs, zone) et la capture « distance ».

#### Diagramme — états des ennemis à distance (`enemy_ranged.gd`)

```mermaid
stateDiagram-v2
    state "CHERCHE_CIBLE" as Cherche
    state "APPROCHE<br/>se place à portée (voir ci-dessous)" as Approche
    state "ANNONCE<br/>immobile, clignote<br/>suit la cible, puis visée figée à mi-annonce" as Annonce
    state "ATTAQUE<br/>une ou plusieurs salves" as Attaque
    state "RECUPERE<br/>immobile un court instant" as Recupere

    [*] --> Cherche
    Cherche --> Approche : cible trouvée
    Approche --> Cherche : cible morte ou détruite
    Approche --> Annonce : attaque prête, à portée, face à la cible, ligne de tir dégagée
    Annonce --> Attaque : fin de l'annonce
    Attaque --> Recupere : dernière salve tirée
    Recupere --> Cherche : fin de la récupération
```

| | Tireur | Spray | AOE |
|---|---|---|---|
| Annonce | 0,6 s | 0,8 s | 0,8 s |
| Attaque | 1 projectile | 3 salves de 5, toutes les 0,15 s | 1 zone au sol |
| Récupère | 0,5 s | 0,6 s | 1 s |
| Attaque prête | 2,5 s après la précédente | 3,5 s | 6 s |
| Ligne de tir exigée | oui | oui | non (tir en cloche) |
| Face à la cible à | 15° | 20° | 30° |

#### Diagramme — déplacement pendant `APPROCHE` (à chaque frame)

```mermaid
flowchart TD
    A([APPROCHE]) --> W{"Bloqué contre un mur ?"}
    W -- oui --> D["Longe le mur du côté de la cible<br/>(contournement, 3 s max)"]
    W -- non --> B{"Plus loin que 90 % de la portée,<br/>ou pas de ligne de tir ?"}
    B -- oui --> F[Avance vers la cible]
    B -- non --> C{"Plus près que min_range ?"}
    C -- oui --> R["Recule (60 % de la vitesse)"]
    C -- non --> S[Reste sur place]
    F --> E["+ pas de côté si un autre ennemi<br/>est à moins de 3 m (écartement)"]
    R --> E
    S --> E
```

Distances : Tireur entre 12 et 20 m (avance au-delà de 18 m), Spray entre 4 et 9 m,
AOE entre 6 et 16 m.

#### Diagramme — zone de l'AOE (`aoe_zone.gd`)

```mermaid
sequenceDiagram
    participant A as AOE
    participant Z as Zone au sol
    participant J as Joueur
    participant O as Objectif
    A->>A: Annonce 0,8 s (clignote, vise)
    A->>Z: Pose la zone sous la cible (rayon 4 m)
    Note over Z: Disque rouge, un disque intérieur<br/>grandit pendant 1,5 s
    J-->>Z: Le joueur peut en sortir
    Z->>J: Explosion : 25 dégâts si à moins de 4 m + 0,6 m
    Z->>O: 25 dégâts si le bord du bâtiment est dans la zone
    Note over Z: Éclat 0,3 s puis disparaît
```

**Écartement — Fait** (`EnemyBase._separation_strafe`) : un ennemi à moins de 3 m
(`separation_radius`) pousse les autres de côté ; pile dans l'axe, chacun part
d'un côté différent. Les Mêlée prêts à frapper ne font plus la queue : deux Mêlée
lancés l'un derrière l'autre s'écartent de 1,6 m et attaquent tous les deux. Ceux
en passage libre sont ignorés.
### Boss — **Question**

À décider : un boss toutes les N vagues, ou un seul boss final ? Proposition : un boss
qui combine les 4 types d'attaques par phases et se protège avec des structures de buff
à détruire d'abord.

### Structures ennemies — **Décidé** (principe)

Bâtiments aliens qui apparaissent pendant les vagues et **renforcent les ennemis dans
leur rayon** tant qu'ils ne sont pas détruits.

| Structure | Buff (proposé) |
|---|---|
| Générateur de bouclier | Bouclier qui absorbe X dégâts sur les ennemis proches |
| Accélérateur | Vitesse de déplacement et d'attaque +30 % |
| Autres pistes | Soin sur la durée, renfort de dégâts, apparition de petits ennemis (nid) |

- Implémentation : `Area3D` de rayon R ; à l'entrée et à la sortie, appliquer ou retirer
  un `Buff` sur l'ennemi. Lien visuel (rayon lumineux)
  entre la structure et chaque ennemi buffé, pour qu'on comprenne quoi détruire.
- Elles ont des PV, et une destruction satisfaisante (grosse explosion = récompense).

**Décidé** (15/12/2026), **Fait** (étape 6) :

- Trois structures : **Générateur de bouclier**, **Accélérateur**, **Nid**.
- Elles **tombent du ciel près de la base**, entre 15 et 25 m d'un objectif intact (sur
  le sol de la lune, à 8 m au moins des objectifs, des autres structures et du robot).
  Une ombre au sol annonce l'impact ; invulnérables et sans effet pendant la chute (0,9 s).
- Bouclier du Générateur : **une seule fois par ennemi** (pas de recharge). Hors du rayon,
  ce qui en reste est inactif ; il revient tel quel si l'ennemi rentre.
- **Pas de cumul** : deux structures du même type comptent comme une.

| Structure | Effet | Valeurs (**Proposé**) |
|---|---|---|
| Générateur de bouclier (bleu) | Chaque ennemi dans le rayon a un bouclier qui absorbe les dégâts avant ses PV (bulle bleue autour de lui, éclat quand elle est touchée) | 40 PV ; rayon 12 m ; bouclier 4 |
| Accélérateur (orange) | Marche **et** minuteries d'attaque (annonce, récupération, cadence de tir) +30 % (anneau orange sous l'ennemi) | 30 PV ; rayon 12 m ; +30 % |
| Nid (violet) | Pond une **larve** (petit Mêlée : 1 PV, 11 m/s, 4 dégâts, charge à 5 m) toutes les 4 s, au plus 4 vivantes ; les larves restent après sa destruction | 50 PV ; 1re larve 1,5 s après la pose |

Rayons lumineux de la couleur de la structure vers chaque ennemi buffé, cercle au sol
montrant la portée. À la destruction : boule de feu, éclair et débris. Les balles du
joueur touchent les structures ; le robot et les ennemis s'y cognent (les ennemis les
contournent). Code : `scripts/enemy_structure.gd` (base, aura, rayons, chute),
`scripts/structure_nest.gd`, `scripts/explosion.gd` ; buffs dans `enemy_base.gd`
(`add_buff`, `remove_buff`, `attack_speed_scale`) ; bouclier dans `Health.shield`.
Vérifié par `tools/tests/test_structures.tscn` et la capture « structures ».

```mermaid
stateDiagram-v2
    state "CHUTE<br/>0,9 s, ombre au sol<br/>invulnérable, sans effet" as Chute
    state "ACTIVE<br/>aura : buff aux ennemis dans le rayon<br/>Nid : pond des larves" as Active
    state "DÉTRUITE<br/>buffs retirés, explosion" as Detruite
    [*] --> Chute : la vague la fait apparaître près de la base
    Chute --> Active : posée au sol
    Active --> Detruite : PV à 0
    Detruite --> [*]
```

```mermaid
flowchart TD
    E["Un ennemi entre dans le rayon"] --> T{"Type de structure ?"}
    T -- Accélérateur --> V["Vitesse et cadence x 1,3<br/>(une seule fois, même avec 2 Accélérateurs)"]
    T -- Générateur --> D{"Déjà reçu un bouclier ?"}
    D -- non --> B["Bouclier plein (4)"]
    D -- oui --> R["Ce qui reste du premier<br/>(pas de recharge)"]
    V --> S["Il sort du rayon, ou la structure est détruite :<br/>buff retiré (gardé si une autre du même type le couvre)"]
    B --> S
    R --> S
```

---

## 6. Armes

- Une arme = une scène dont l'origine est le point d'attache et qui contient un
  `Marker3D` nommé `Muzzle` (convention existante, voir `robot_body.gd`).
- Bras gauche = tir principal, bras droit = tir secondaire (existant).
- **Proposé** : statistiques dans une ressource `WeaponData` (cadence, dégâts, vitesse,
  dispersion, nombre de projectiles, type de projectile) pour que changer d'arme ne
  demande que de remplacer la pièce.
- Visuel : canons et projectiles **émissifs** (voir §9), flash au canon.
- **Décidé** — toucher une cible qui bouge : c'est au joueur d'**anticiper** (pas
  d'aide à la visée), et les balles sont **plus larges pour toucher** que pour
  le décor. Chaque balle a une zone de touche (`bullet_hit_radius` 0,6 m, contre
  0,13 m de balle visible) qui ne voit que les Hurtbox : elle ne s'écrase pas
  plus tôt sur le sol ou les rochers. La vitesse des ennemis sera variable
  (selon le type, §5). Mesure (`tools/tests/mesure_tir.tscn`, ennemi à 8 m/s
  entre 20 et 35 m, balles à 30 m/s) : 0 % de touches sans anticipation ; en
  anticipant, 33 % avec la balle visible, 66 % à 0,6 m, 83 % à 0,8 m.

#### Réglages de la difficulté d'anticipation — **Proposé** (à ajuster en jouant)

**Ce qu'il faut anticiper.** Avance à donner sur la cible = vitesse de l'ennemi
× distance ÷ vitesse des balles. Par exemple, à 25 m, un ennemi à 8 m/s avec des
balles à 30 m/s demande de viser 6,7 m devant lui.

**La marge d'erreur.** Le joueur a droit à une erreur égale à la largeur de
touche, soit `bullet_hit_radius` + le rayon de la Hurtbox de l'ennemi (0,6 m
aujourd'hui). Divisée par la vitesse de l'ennemi, elle donne l'erreur de timing
permise.

Valeurs pour un ennemi à 8 m/s, Hurtbox de 0,6 m :

| `bullet_hit_radius` | Largeur de touche | Erreur permise (à 8 m/s) | Touches en anticipant (mesure) | Ressenti visé |
|---|---|---|---|---|
| 0 (balle visible, 0,13 m) | 0,73 m | 0,09 s | 33 % | Exigeant : précision réelle |
| 0,4 m | 1,0 m | 0,125 s | 55 % | Difficile |
| **0,6 m (actuel)** | 1,2 m | 0,15 s | 66 % | Normal : anticiper suffit |
| 0,8 m | 1,4 m | 0,175 s | 83 % | Facile |
| 1,0 m | 1,6 m | 0,2 s | — | Très facile (risque : toucher sans viser) |

**Les autres réglages qui changent la difficulté**

| Réglage | Où | Effet |
|---|---|---|
| `bullet_hit_radius` | `player.gd` (plus tard `WeaponData`, par arme) | Marge d'erreur : le réglage principal |
| `bullet_speed` (30 m/s) | `player.gd` | Plus rapide = moins d'avance à donner (×2 vitesse = ½ avance), mais le tir courbe se voit moins |
| Vitesse de l'ennemi (`move_speed` : 8 m/s pour la cible errante des mesures, 10 m/s ±10 % pour le Mêlée) | `EnemyData` (§5), variable selon le type | Plus rapide = plus d'avance et moins de marge de temps |
| Rayon de la Hurtbox de l'ennemi (0,6 m) | `enemy.tscn` (plus tard par type) | Cibles grosses (Tank) faciles, petites (Kamikaze) difficiles |
| `bullet_size_ratio` (0,15) | `player.gd` | Taille visible seulement : ne change pas la touche |

**Comment ajuster**
1. Changer la valeur dans `player.gd`, ou dans l'inspecteur sur le joueur.
2. Lancer `bash tools/protocole.sh mesures`. La ligne « tir » donne le % de
   touches en anticipant et droit sur l'ennemi.
3. Garder 0 % droit sur l'ennemi, pour que l'anticipation reste nécessaire.
   Viser entre 50 et 80 % de touches en anticipant.
- **Convergence** (existe, `player.gd` `_converge_direction()`) : le viseur est
  tracé depuis l'axe du robot et les balles des deux bras convergent sur le point
  visé. **Envisagé** : s'en servir pour la **portée des armes** — chaque arme
  aurait une distance de convergence (dans `WeaponData`) : en deçà et au-delà,
  les balles s'écartent du viseur, ce qui donne à chaque arme une distance
  efficace (courte pour un fusil à pompe, longue pour un fusil de précision).

---

## 7. Robot personnalisable

### Existant

`scripts/robot_body.gd` (`RobotBody`) : robot monté pièce par pièce sur des sockets.
`set_part("Propulseur", scene)` remplace une pièce.

```
Base (suit le déplacement)
  Chassis, Roues ×6
Corps (regarde devant)
  Propulseur, Antenne
  BrasGauche/ArmeGauche (tir principal)
  BrasDroit/ArmeDroite (tir secondaire)
```

Les sources sont dans `assets/robot/source/Robot_modulaire.blend` et sont exportées par
`export_parts.py` vers `assets/robot/parts/*.gltf`.

### Cible — **Proposé**

Chaque pièce apporte une ressource `PartData` : modificateurs de stats (vitesse, PV,
accélération…) **et/ou** un changement de gameplay :

| Rubrique | Exemples d'effet gameplay |
|---|---|
| Chassis / roues | Chenilles : lent mais pas de recul ; roues légères : plus d'inertie, plus de vitesse |
| Propulseur | Donne ou modifie le saut, double saut, dash, hover |
| Antenne | Radar (ce que montre la mini-carte, §3), portée de visée, temps de recharge des pouvoirs |
| Bras / armes | Type de tir (rafale, fusil à pompe, laser continu, lance-roquettes) |
| Corps | PV, bouclier, pouvoir actif principal |

Le joueur recalcule ses stats en additionnant les `PartData` montées (signal
`parts_changed` de `RobotBody`).

---

## 8. Multijoueur — **Envisagé** (pas pour tout de suite)

On ne le code pas maintenant, mais on évite de se fermer la porte :

- **Séparer l'intention de l'exécution** : le joueur lit les entrées dans
  `_get_move_input()` / `_get_turn_angle()` (déjà le cas). En réseau, ces valeurs
  viendront du client propriétaire.
- **Pas de singletons « le joueur »** : toujours passer par le groupe `players` (il peut y
  en avoir plusieurs), et ne jamais supposer `get_first_node_in_group("player")`.
- **L'état du jeu vit à un seul endroit** (PV, vagues, objectifs) : un nœud ou autoload
  `GameState` qui deviendra autorité serveur.
- Les dégâts sont appliqués par une seule fonction `take_damage(amount, source)`, facile
  à réserver au serveur plus tard.
- Cible probable : Godot High-level Multiplayer (`MultiplayerSpawner` /
  `MultiplayerSynchronizer`), coop 2–4 joueurs, hôte qui fait autorité.
- **Question** : coop seulement, ou du versus aussi ?

---

## 9. Direction visuelle

| Sujet | Statut | Notes |
|---|---|---|
| **Cel shading** | **Question** (piste forte) | Shader toon : 2–3 paliers de lumière + contour (outline par coque inversée ou post-process). À tester sur le robot et un ennemi avant de généraliser. Doit rester compatible avec la texture lunaire procédurale. |
| **Lumières des armes** | **Décidé** | Matériaux émissifs + **bloom** (`WorldEnvironment` → Glow) ; projectiles émissifs, petite `OmniLight3D` courte durée sur le flash et les impacts. Les textures `*_Emissive.png` du robot existent déjà. |
| **Ennemis aliens** | **Décidé** | Formes organiques (contraste avec le robot mécanique), une couleur d'identification par type, points faibles lumineux. |
| Lune | Existant | Cratères en relief, impacts noircis, poussière (`assets/planet/source/lune.py`). |

Palette proposée : lune grise et froide, joueur et armes en orange / cyan chaud,
aliens dans des teintes saturées (vert acide, violet, magenta) pour ressortir sur le gris.

Performance : beaucoup d'ennemis et de projectiles → particules GPU, pool de
projectiles, peu de lumières dynamiques simultanées (les flashs vivent 1–3 frames).

---

## 10. Architecture technique

**Moteur** : Godot 4.7, rendu Forward+, physique Jolt. Langage : GDScript.

### Arborescence

```
scenes/   main.tscn (niveau), player.tscn, bullet.tscn, decor.tscn, robot/…
scripts/  un script par rôle (planet_walker, player, enemy_base, enemy_melee, bullet, wave_manager…)
data/     ressources de réglage : ennemis/ (EnemyData), vagues/ (WaveData)
assets/   <famille>/source/ (fichiers .blend et scripts Blender, ignorés par Godot via .gdignore)
          <famille>/*.glb|gltf, textures/, materials/
docs/     ce document
```

### Briques à créer — **Proposé**

| Brique | Rôle |
|---|---|
| `Health` (nœud composant, **existe**) | `max_hp`, `hp`, `take_damage(amount, source)`, signaux `damaged`, `died`. Utilisé par le joueur, les ennemis, les objectifs et les structures. |
| `Hurtbox` (`Area3D`, **existe**) | Reçoit les projectiles et les attaques, relaie vers `Health`. Sur la couche de son propriétaire ; les balles ignorent les corps des persos et ne touchent que les Hurtbox (et le monde). |
| `enemy_base.gd` + `EnemyData` (**existent**) | Base commune des 4 types d'ennemis (§5) : stats, PV, cible, rotation vers la cible, mort (signal `killed`). |
| `EnemyRanged` (**existe**) | Base des ennemis à distance (Tireur, Spray, AOE) : portée, annonce, salves, projectiles ennemis. |
| `WaveManager` (**existe**) | Lit les `WaveData`, fait apparaître les ennemis, signale le début et la fin des vagues. |
| `GameState` (nœud de `main.tscn`, **existe**) | Victoire ou défaite, objectifs restants ; plus tard le score. |
| `Objective` (**existe**) | Objectif à protéger accroché à un bâtiment du décor : PV, Hurtbox, signal `destroyed`. |
| `Events` (autoload, bus de signaux) | `enemy_killed`, `objective_damaged`… pour découpler le HUD et les effets. |
| `Energy` + `Ability` (**existent**) | Jauge d'énergie commune et base des pouvoirs (§4). |
| `EnemyStructure` (**existe**) | Structure ennemie de buff (§5) : chute, aura, rayons, destruction ; buffs reçus par `EnemyBase` (`add_buff` / `remove_buff`), bouclier dans `Health.shield`. |
| `ProjectilePool` | Réutilise les balles au lieu de faire `instantiate()` / `queue_free()` en continu. |

### Groupes

`planets` (existant), `players`, `enemies`, `objectives`, `enemy_structures`, `spawn_points`.

### Couches de collision — **Décidé** (dans `project.godot`, constantes dans `scripts/collision_layers.gd`)

| # | Nom | Exemple |
|---|---|---|
| 1 | monde | lune, rochers, montagnes, structures du décor |
| 2 | joueur | |
| 3 | ennemis | |
| 4 | projectiles_joueur | touchent : monde, ennemis, structures ennemies |
| 5 | projectiles_ennemis | touchent : monde, joueur, objectifs |
| 6 | objectifs | |
| 7 | structures_ennemies | corps et Hurtbox des structures ennemies : le robot et les ennemis s'y cognent, les balles du joueur les touchent, celles des ennemis les traversent |
| 8 | zones | auras de buff, zones AOE, trace brûlante |

---

## 11. Pipeline des assets 3D

- **Blender 5.3** (piloté par Claude via l'outil Blender). Les modèles procéduraux sont
  générés par des **scripts Python versionnés** (`lune.py`, `props.py`,
  `export_parts.py`) : on modifie le script puis on régénère, on ne retouche pas l'export
  à la main.
- Export : `.glb` (props, lune) ou `.gltf` (pièces du robot). Origine **au sol**, +Y en
  haut dans Godot, mètres.
- Collision : suffixe de nom `-convcol` (convexe) ou `-col` (concave) → Godot génère le
  `StaticBody3D` à l'import.
- Pièces du robot : origine = point d'attache du socket ; les armes contiennent un objet
  ou marqueur `Muzzle`.
- Matériaux : PBR (base color, normal OpenGL, roughness, AO, emissive) aujourd'hui ;
  à adapter si le cel shading est adopté.
- Nommage des fichiers en français, en minuscules avec `_` (`tour_antenne.glb`).

---

## 12. Conventions de code (observées dans le projet)

- Commentaires et noms d'exports **en français**, doc avec `##` au-dessus des `@export`.
- Tout paramètre de réglage est un `@export` (avec `@export_group`) pour ajuster dans
  l'éditeur, unités indiquées en commentaire (m, m/s, degrés).
- Les classes de base exposent des fonctions `_get_…()` que les enfants redéfinissent
  (motif de `PlanetWalker`).
- Messages de commit en français, courts, qui décrivent l'effet visible.

---

## 13. Questions ouvertes (à trancher avec l'équipe)

1. ~~Défaite si le joueur meurt ?~~ **Décidé** : oui, la mort du joueur termine la partie.
2. Boss : toutes les N vagues ou un boss final ? Combien ?
3. Cel shading : oui / non (faire un test visuel d'abord).
4. Personnalisation : entre les vagues, avant la partie seulement, ou par ramassage d'objets ?
   **Décidé** pour les pouvoirs (15/12/2026) : un pouvoir choisi avant la partie (§4,
   « Équipement avant la partie »). Reste ouvert pour les pièces du robot (§7).
5. ~~Les pouvoirs consomment-ils une jauge d'énergie commune ou ont-ils chacun leur recharge ?~~
   **Décidé** (15/12/2026) : une **jauge d'énergie commune**, celle du sprint (voir §4).
6. Multijoueur : coop seulement ? Nombre de joueurs ?
7. ~~Les ennemis tirent-ils des balles qui suivent la courbure ?~~ **Décidé** : oui.

---

## 14. Feuille de route proposée

1. ~~**Combat de base** : `Health` / `Hurtbox`, dégâts des balles, mort de l'ennemi, HUD des PV.~~ **Fait.**
2. ~~**Ennemi Mêlée** + `WaveManager` simple → première boucle jouable.~~ **Fait.**
3. ~~**Objectifs** à protéger + conditions de victoire et de défaite.~~ **Fait.**
4. ~~Ennemis **Tireur**, **Spray**, **AOE**.~~ **Fait.**
5. ~~**Pouvoirs** (bouclier, trace brûlante, sprint amélioré).~~ **Fait**, avec le panneau d'équipement.
6. ~~**Structures ennemies** de buff.~~ **Fait** (Générateur de bouclier, Accélérateur, Nid).
7. **Game feel** (§3) en continu, à chaque étape : T77 à T81 (secousse caméra, impacts et morts, tir, déplacement, sons).
8. Personnalisation avec effets de gameplay (`PartData`) : T82, après la question 4 du §13.
9. Direction visuelle (test cel shading, bloom, modèles aliens) : T83, après la question 3.
10. Boss : T84, après la question 2.
11. Multijoueur : T85 (**Envisagé**, question 6).

Suivi au quotidien : Google Sheet « GA_tasks »
(https://docs.google.com/spreadsheets/d/1siwtjNvCatW-xlVhkPBaSpHQqSB56tXyaj6ygAOkSGo).

### Reprise — point au 15/12/2026 (fin de journée)

Étapes 1 à 6 faites (combat de base, Mêlée, objectifs, Tireur / Spray / AOE, écartement,
pouvoirs et panneau d'équipement, structures ennemies), branche `feature/controller`,
poussée sur GitHub. Protocole complet : tout est bon. Pour jouer : `bash tools/jouer.sh`
(écran Philips ; les captures s'y ouvrent aussi).

Fait après les premières parties jouées (15/12, T67 à T76) :

- sprint réduit de moitié (~10 m par sprint, 23 m/s) ;
- corrections vues en jouant : Sprint offensif branché deux fois, balle d'un tireur mort
  avant l'impact (aucun dégât), structure tombée trop près d'un bâtiment ;
- **mini-carte** en globe en bas à droite (§3) : ennemis en points de couleur, agglomérés
  quand ils sont proches (taille du point, sans chiffre), structures, objectifs, cercle
  rouge autour du robot quand un ennemi est à moins de 12 m. Les repères au bord de
  l'écran ont été essayés puis abandonnés (T69, T70, T72, T73).

Prochaines tâches (Google Sheet « GA_tasks », statut « À faire ») :

1. T61 : jouer chaque pouvoir et régler les valeurs **Proposé** du §4 (coûts 40 / 35 / 50 %,
   durées, dégâts de la trace et du sprint offensif, poussée de la bulle).
2. T62 : équilibrer les ennemis et les vagues en jouant (valeurs **Proposé** du §5 et du §2,
   dont les structures : PV, rayon, bouclier 4, +30 %, ponte du Nid).
3. Étape 7, game feel (§3) : T77 secousse caméra (`add_trauma`), T78 impacts et morts des
   ennemis, T79 tir, T80 déplacement, T81 sons.
4. Étape 8, personnalisation (`PartData`, §7) : T82, après la question 4 du §13.
5. Plus tard : T83 direction visuelle (question 3), T84 boss (question 2), T85 multijoueur
   (**Envisagé**, question 6) ; T38 portée des armes par convergence (**Envisagé**, §6).
