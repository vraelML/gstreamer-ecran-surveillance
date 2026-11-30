#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

VIDEO_SINK="ximagesink"
GST_FLAGS=(-q)

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    echo "Usage : $0 [--test] <fichier_video>"
    exit 0
fi

if [[ "${1:-}" == "--test" ]]; then
    VIDEO_SINK="fakesink"
    GST_FLAGS=(-m)
    export LC_ALL=C
    shift
fi

if [[ $# -ne 1 ]]; then
    echo "Erreur : un chemin de fichier est attendu. Usage : $0 [--test] <fichier_video>" >&2
    exit 1
fi

TARGET_FILE="$1"
if [[ ! -r "$TARGET_FILE" || ! -s "$TARGET_FILE" ]]; then
    echo "Erreur : le fichier '$TARGET_FILE' est introuvable, illisible ou vide." >&2
    exit 1
fi

echo "Lecture de l'enregistrement : $TARGET_FILE"
exec gst-launch-1.0 "${GST_FLAGS[@]}" \
    filesrc location="$TARGET_FILE" \
    '!' decodebin \
    '!' videoconvert \
    '!' "$VIDEO_SINK" sync=false
