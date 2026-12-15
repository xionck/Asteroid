#!/usr/bin/env bash
# Lance le jeu pour un test à la main, sur un écran choisi.
#
#   bash tools/jouer.sh             # sur l'écran 1 (le Philips PHL 242V8, à droite)
#   ECRAN=0 bash tools/jouer.sh     # sur l'écran principal (Dell)
#   bash tools/jouer.sh res://tools/tests/test_pouvoirs.tscn   # une autre scène
#
# Numéros d'écran de Godot : 0 = Dell (principal, à gauche), 1 = Philips (à droite).
# GODOT peut être changé : GODOT=/chemin/godot.exe bash tools/jouer.sh

set -u
cd "$(dirname "$0")/.."
GODOT="${GODOT:-C:/Users/samue/Desktop/Godot/Godot_v4.7.2-stable_win64_console.exe}"
ECRAN="${ECRAN:-1}"
exec "$GODOT" --path . --screen "$ECRAN" "$@"
