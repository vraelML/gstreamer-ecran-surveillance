#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

CONF_FILE="${TEAM_CONFIG:-config/team.conf}"
if [[ ! -r "$CONF_FILE" ]]; then
    echo "Erreur : impossible de lire la configuration '$CONF_FILE'." >&2
    exit 1
fi

# shellcheck disable=SC1090
source "$CONF_FILE"

for var in PATTERN WIDTH HEIGHT FPS PORT OVERLAY_POSITION CONTAINER NETWORK_CODEC RUNTIME; do
    if [[ -z "${!var:-}" ]]; then
        echo "Erreur : variable '$var' manquante dans $CONF_FILE." >&2
        exit 1
    fi
done
TEAM_NAMES="${TEAM_NAMES:-Lilian Macrez}"

case "$CONTAINER" in
    matroska) RECORD_EXT="mkv" ;;
    mpegts)   RECORD_EXT="ts" ;;
    *)
        echo "Erreur : conteneur non supporte '$CONTAINER' (matroska ou mpegts attendu)." >&2
        exit 1
        ;;
esac

if [[ ! -x build/monitor_sender ]]; then
    echo "Erreur : binaire build/monitor_sender absent. Lance d'abord ./scripts/build.sh." >&2
    exit 1
fi

mkdir -p artifacts
OUTPUT_FILE="artifacts/enregistrement.${RECORD_EXT}"

echo "Demarrage de monitor_sender (${PATTERN}, ${WIDTH}x${HEIGHT} @ ${FPS} fps, port ${PORT})..."
exec ./build/monitor_sender \
    --pattern "$PATTERN" \
    --width "$WIDTH" \
    --height "$HEIGHT" \
    --fps "$FPS" \
    --port "$PORT" \
    --codec "$NETWORK_CODEC" \
    --overlay-position "$OVERLAY_POSITION" \
    --team "$TEAM_NAMES" \
    --duration "$RUNTIME" \
    --output "$OUTPUT_FILE" \
    "$@"
