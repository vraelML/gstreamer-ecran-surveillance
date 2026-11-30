#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

export LC_ALL=C

CONF_FILE="${TEAM_CONFIG:-config/team.conf}"
if [[ ! -r "$CONF_FILE" ]]; then
    echo "Erreur : impossible de lire $CONF_FILE." >&2
    exit 1
fi

# shellcheck disable=SC1090
source "$CONF_FILE"

case "${CONTAINER:-}" in
    matroska) RECORD_EXT="mkv" ;;
    mpegts)   RECORD_EXT="ts" ;;
    *)
        echo "Erreur : conteneur inconnu '${CONTAINER:-}'." >&2
        exit 1
        ;;
esac

if [[ ! -x build/monitor_sender ]]; then
    echo "Erreur : compile d'abord le projet avec ./scripts/build.sh." >&2
    exit 1
fi

EXP_DIR="artifacts/experiment"
CSV_OUT="${EXP_DIR}/measurements.csv"
DURATION_SEC=45

mkdir -p "$EXP_DIR"
echo "fps,duration_target_s,real_time_s,user_cpu_s,sys_cpu_s,file_size_bytes" > "$CSV_OUT"

# Format de sortie pour la commande interne time de Bash
TIMEFORMAT='%3R %3U %3S'

for test_fps in 5 15; do
    out_video="${EXP_DIR}/capture-${test_fps}fps.${RECORD_EXT}"
    out_log="${EXP_DIR}/sender-${test_fps}fps.log"
    time_file="${EXP_DIR}/time-${test_fps}fps.txt"

    echo "Lancement de la mesure : ${test_fps} fps pendant ${DURATION_SEC} secondes..."
    {
        time timeout --kill-after=3s 65s ./scripts/sender.sh \
            --headless \
            --duration "$DURATION_SEC" \
            --fps "$test_fps" \
            --output "$out_video" > "$out_log" 2>&1
    } 2> "$time_file"

    read -r real_s user_s sys_s < "$time_file"
    size_bytes="$(stat -c '%s' -- "$out_video")"

    echo "${test_fps},${DURATION_SEC},${real_s},${user_s},${sys_s},${size_bytes}" >> "$CSV_OUT"
done

echo "Mesures terminees. Resultats enregistres dans $CSV_OUT :"
cat "$CSV_OUT"
