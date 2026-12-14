# GunningAsteroid

Shoot them up 3D sur une lune sphérique (Godot 4.7, GDScript, physique Jolt).

**Avant toute tâche de gameplay, d'ennemis, de visuel ou d'architecture, lire
[docs/conception.md](docs/conception.md)** : vision, piliers, décisions prises,
propositions et questions ouvertes. Ne pas implémenter une « Question » sans demander.
Mettre le document à jour quand une décision est prise.

- Code, commentaires et commits en français (voir §12 du document).
- Assets 3D générés par des scripts Blender versionnés dans `assets/*/source/` (voir §11).
- Tester une feature : `bash tools/protocole.sh` (tests, mesures, planches de photos
  dans `rapports/`), voir [docs/protocole_test.md](docs/protocole_test.md).
- Suivi des tâches : Google Sheet « GA_tasks » (https://docs.google.com/spreadsheets/d/1siwtjNvCatW-xlVhkPBaSpHQqSB56tXyaj6ygAOkSGo).
  Onglet « Tâches » (ID Txx, statut, branche, commit, date, notes) et onglet « Commits »
  (le plus récent en haut). Le mettre à jour après chaque commit.
