#!/usr/bin/env bash
# Protocole de test de GunningAsteroid (voir docs/protocole_test.md).
#
#   bash tools/protocole.sh                 # tests + mesures + toutes les captures
#   bash tools/protocole.sh tests           # tests automatiques seulement (sans fenêtre)
#   bash tools/protocole.sh capture sprint  # une ou plusieurs captures
#   bash tools/protocole.sh mesures         # mesures chiffrées (caméra, envol)
#
# Résultat : rapports/rapport.md, rapports/captures/*.png, rapports/logs/*.txt
# Code de sortie : 0 si tous les tests passent.
# GODOT peut être changé : GODOT=/chemin/godot.exe bash tools/protocole.sh
# Les fenêtres des captures s'ouvrent sur l'écran ECRAN (1 = Philips, à droite ;
# ECRAN=0 bash tools/protocole.sh pour l'écran principal).

set -u
cd "$(dirname "$0")/.."
GODOT="${GODOT:-C:/Users/samue/Desktop/Godot/Godot_v4.7.2-stable_win64_console.exe}"
ECRAN="${ECRAN:-1}"
OUT=rapports
mkdir -p "$OUT/logs" "$OUT/captures"
touch "$OUT/.gdignore"  # Godot n'importe pas les PNG du rapport
RAPPORT="$OUT/rapport.md"
ECHECS=0

ligne() { echo "$*" | tee -a "$RAPPORT"; }

# Erreurs de script dans un log (en plus du code de sortie).
erreurs() { grep -E "SCRIPT ERROR|Parse Error|ERROR:" "$1" | grep -v "^ERROR: Condition" | head -5; }

entete() {
	: > "$RAPPORT"
	ligne "# Rapport de test — $(date '+%d/%m/%Y %H:%M')"
	ligne ""
	ligne "Commit \`$(git rev-parse --short HEAD)\` sur \`$(git branch --show-current)\`$(git diff --quiet 2>/dev/null || echo ' (+ modifications non committées)')"
	ligne ""
}

# Le projet se charge et la scène principale tourne 5 s sans erreur.
demarrage() {
	ligne "## Démarrage du jeu"
	local log="$OUT/logs/demarrage.txt"
	timeout 120 "$GODOT" --headless --path . --quit-after 300 > "$log" 2>&1
	local err; err=$(erreurs "$log")
	if [ -z "$err" ]; then ligne "- ok : la scène principale tourne 5 s sans erreur"
	else ligne "- **ÉCHEC** : erreurs au lancement"; ligne '```'; ligne "$err"; ligne '```'; ECHECS=$((ECHECS+1)); fi
	ligne ""
}

tests() {
	ligne "## Tests automatiques"
	for scene in tools/tests/test_*.tscn; do
		local nom; nom=$(basename "$scene" .tscn)
		local log="$OUT/logs/$nom.txt"
		timeout 300 "$GODOT" --headless --path . "res://$scene" > "$log" 2>&1
		local code=$?
		local err; err=$(erreurs "$log")
		if [ $code -eq 0 ] && [ -z "$err" ]; then
			ligne "- ok : $nom ($(grep -c '^  ok' "$log") vérifications)"
		else
			ECHECS=$((ECHECS+1))
			ligne "- **ÉCHEC** : $nom (code $code)"
			ligne '```'
			ligne "$(grep -E '^  ÉCHEC' "$log")"
			[ -n "$err" ] && ligne "$err"
			[ $code -eq 124 ] && ligne "(bloqué : arrêté au bout de 300 s)"
			ligne '```'
		fi
	done
	ligne ""
}

mesures() {
	ligne "## Mesures"
	local log="$OUT/logs/mesure_camera.txt"
	timeout 120 "$GODOT" --headless --path . res://tools/tests/mesure_camera.tscn > "$log" 2>&1
	grep -E "retard" "$log" | sed 's/^/- caméra : /' | tee -a "$RAPPORT"
	log="$OUT/logs/mesure_envol.txt"
	timeout 280 "$GODOT" --headless --path . --quit-after 6000 res://tools/tests/mesure_envol.tscn > "$log" 2>&1
	grep -iE "pire|max|bilan" "$log" | tail -3 | sed 's/^/- envol : /' | tee -a "$RAPPORT"
	log="$OUT/logs/mesure_tir.txt"
	timeout 280 "$GODOT" --headless --path . res://tools/tests/mesure_tir.tscn > "$log" 2>&1
	grep "^rayon" "$log" | sed 's/^/- tir : /' | tee -a "$RAPPORT"
	ligne ""
}

capture() {
	local nom=$1
	local log="$OUT/logs/capture_$nom.txt"
	rm -f "$OUT/captures/$nom.png"
	timeout 120 "$GODOT" --path . --screen "$ECRAN" --resolution 1280x720 --fixed-fps 60 \
		res://tools/capture/scenario.tscn -- --scenario="$nom" > "$log" 2>&1
	ligne "### $nom"
	ligne "$(grep '^SCÉNARIO' "$log" | sed 's/^SCÉNARIO [^:]*: //')"
	ligne ""
	if [ -f "$OUT/captures/$nom.png" ]; then
		ligne "![${nom}](captures/$nom.png)"
		ligne ""
		grep '^PHOTO' "$log" | sed 's/^PHOTO /- photo /' | tee -a "$RAPPORT"
	else
		ECHECS=$((ECHECS+1))
		ligne "- **ÉCHEC** : pas de planche"; ligne '```'; ligne "$(tail -5 "$log")"; ligne '```'
	fi
	local err; err=$(erreurs "$log")
	[ -n "$err" ] && { ligne '```'; ligne "$err"; ligne '```'; }
	ligne ""
}

# Les captures ouvrent une vraie fenêtre : sans précaution, elle passe au
# premier plan et vole le clavier au logiciel en cours. Pendant les captures,
# un override.cfg (lu par Godot au lancement, à côté de project.godot) rend la
# fenêtre impossible à activer (window/size/no_focus) ; il est retiré à la fin,
# même si le script est interrompu. Un override.cfg déjà présent n'est pas touché.
OVERRIDE=override.cfg
OVERRIDE_POSE=0
poser_override() {
	if [ -e "$OVERRIDE" ]; then
		echo "(un $OVERRIDE existe déjà : la fenêtre des captures pourra prendre le focus)"
		return
	fi
	printf '; Créé par tools/protocole.sh pendant les captures, retiré à la fin.\n[display]\n\nwindow/size/no_focus=true\n' > "$OVERRIDE"
	OVERRIDE_POSE=1
	trap retirer_override EXIT
}
retirer_override() {
	[ $OVERRIDE_POSE -eq 1 ] && rm -f "$OVERRIDE"
	OVERRIDE_POSE=0
}

captures() {
	ligne "## Captures"
	local noms=("$@")
	if [ ${#noms[@]} -eq 0 ]; then
		mapfile -t noms < <(grep -oE '^	"[a-z_]+": \{' tools/capture/scenarios.gd | grep -oE '[a-z_]+')
	fi
	poser_override
	for n in "${noms[@]}"; do capture "$n"; done
	retirer_override
}

entete
case "${1:-tout}" in
	tests) demarrage; tests ;;
	mesures) mesures ;;
	capture) shift; captures "$@" ;;
	tout) demarrage; tests; mesures; captures ;;
	*) echo "usage : bash tools/protocole.sh [tout|tests|mesures|capture <scénario>...]"; exit 2 ;;
esac
ligne "## Bilan : $([ $ECHECS -eq 0 ] && echo 'tout est bon' || echo "$ECHECS échec(s)")"
exit $([ $ECHECS -eq 0 ] && echo 0 || echo 1)
