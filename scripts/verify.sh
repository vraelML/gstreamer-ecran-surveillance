#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

mkdir -p artifacts

VERIF_LOG="artifacts/verification.log"
RECEIVER_LOG="artifacts/receiver.log"
SENDER_LOG="artifacts/sender.log"
SUMMARY_FILE="artifacts/verification-summary.txt"

: > "$VERIF_LOG"
: > "$RECEIVER_LOG"
: > "$SENDER_LOG"

# Liste des checks repris dans le fichier de resume final
CHECKS=(
    BUILD
    HELP_OPTION
    INVALID_ARGUMENTS
    SENDER_START
    RECEIVER_START
    RTP_RECEPTION
    EOS_HANDLING
    RECORDING_CREATED
    RECORDING_DECODABLE
    DYNAMIC_PROPERTY
    CLEAN_TERMINATION
    OVERALL
)

declare -A STATUS
for key in "${CHECKS[@]}"; do
    STATUS[$key]="FAIL"
done

RECEIVER_PID=""

log_msg() {
    echo "$*" | tee -a "$VERIF_LOG"
}

fail_and_exit() {
    log_msg "ECHEC : $*"
    exit 1
}

cleanup() {
    # Arret garanti des processus fils pour ne rien laisser tourner apres le script
    if [[ -n "$RECEIVER_PID" ]]; then
        kill "$RECEIVER_PID" 2>/dev/null || true
        wait "$RECEIVER_PID" 2>/dev/null || true
        RECEIVER_PID=""
    fi

    : > "$SUMMARY_FILE"
    for key in "${CHECKS[@]}"; do
        echo "${key}=${STATUS[$key]}" >> "$SUMMARY_FILE"
    done

    echo "----- Resume de verification -----"
    cat "$SUMMARY_FILE"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# 1. Verification des outils systeme requis
log_msg "[1/8] Verification des commandes et plugins GStreamer..."
for cmd in cmake pkg-config gst-inspect-1.0 gst-launch-1.0 gst-discoverer-1.0 timeout grep; do
    command -v "$cmd" >/dev/null 2>&1 || fail_and_exit "commande manquante : $cmd"
done

# 2. Lecture et validation de config/team.conf
CONF_FILE="${TEAM_CONFIG:-config/team.conf}"
[[ -r "$CONF_FILE" ]] || fail_and_exit "fichier de configuration illisible : $CONF_FILE"
# shellcheck disable=SC1090
source "$CONF_FILE"

for var in PATTERN WIDTH HEIGHT FPS PORT OVERLAY_POSITION CONTAINER NETWORK_CODEC RUNTIME; do
    [[ -n "${!var:-}" ]] || fail_and_exit "variable '$var' absente de $CONF_FILE"
done

case "$CONTAINER" in
    matroska) RECORD_EXT="mkv" ;;
    mpegts)   RECORD_EXT="ts" ;;
    *)        fail_and_exit "conteneur invalide : $CONTAINER" ;;
esac

case "$NETWORK_CODEC" in
    h264|jpeg) ;;
    *)         fail_and_exit "codec reseau invalide : $NETWORK_CODEC" ;;
esac

REQUIRED_ELEMENTS=(
    videotestsrc capsfilter videobalance textoverlay timeoverlay
    tee queue x264enc h264parse filesink udpsink udpsrc
    rtpjitterbuffer fakesink decodebin videoconvert avdec_h264
)
if [[ "$CONTAINER" == "matroska" ]]; then
    REQUIRED_ELEMENTS+=(matroskamux matroskademux)
else
    REQUIRED_ELEMENTS+=(mpegtsmux tsdemux)
fi
if [[ "$NETWORK_CODEC" == "h264" ]]; then
    REQUIRED_ELEMENTS+=(rtph264pay rtph264depay)
else
    REQUIRED_ELEMENTS+=(jpegenc rtpjpegpay rtpjpegdepay jpegdec)
fi

for elem in "${REQUIRED_ELEMENTS[@]}"; do
    gst-inspect-1.0 "$elem" >/dev/null 2>> "$VERIF_LOG" || fail_and_exit "plugin GStreamer absent : $elem"
done

# 3. Verification de la presence des fichiers attendus
log_msg "[2/8] Verification des fichiers sources et documentaires..."
REQUIRED_FILES=(
    CMakeLists.txt
    src/monitor_sender.c
    README.md
    architecture.md
    CONTRIBUTIONS.md
    AI_USAGE.md
    debug-report.md
    experiment.md
    evidence/pipeline.png
    evidence/measurements.csv
    recordings/sample.mkv
)
for f in "${REQUIRED_FILES[@]}"; do
    [[ -r "$f" ]] || fail_and_exit "fichier requis absent : $f"
done

# 4. Compilation
log_msg "[3/8] Compilation du binaire monitor_sender..."
timeout --kill-after=3s 2m ./scripts/build.sh >> "$VERIF_LOG" 2>&1 || fail_and_exit "la compilation a echoue"
STATUS[BUILD]="PASS"

# 5. Test de --help
log_msg "[4/8] Test de l'option --help..."
HELP_OUT="$(timeout 5s ./build/monitor_sender --help 2>&1)" || fail_and_exit "--help a retourne une erreur"
printf '%s\n' "$HELP_OUT" >> "$VERIF_LOG"
printf '%s\n' "$HELP_OUT" | grep -q -- '--pattern' || fail_and_exit "sortie --help incomplete"
STATUS[HELP_OPTION]="PASS"

# 6. Test du rejet d'arguments invalides
log_msg "[5/8] Test du rejet des arguments invalides..."
TEST_RECORDING="artifacts/test-recording.${RECORD_EXT}"
rm -f -- "$TEST_RECORDING"

BASE_ARGS=(
    --pattern "$PATTERN"
    --width "$WIDTH"
    --height "$HEIGHT"
    --fps "$FPS"
    --port "$PORT"
    --output "$TEST_RECORDING"
    --headless
)

expect_failure() {
    local rc=0
    timeout 5s ./build/monitor_sender "$@" >> "$VERIF_LOG" 2>&1 || rc=$?
    if [[ "$rc" -ne 1 ]]; then
        fail_and_exit "arguments invalides non rejetes (code=$rc) : $*"
    fi
}

expect_failure --headless
expect_failure "${BASE_ARGS[@]}" --fps -5
expect_failure "${BASE_ARGS[@]}" --width 801
expect_failure "${BASE_ARGS[@]}" --pattern inconnu
expect_failure "${BASE_ARGS[@]}" --output artifacts/mauvais.mp4
expect_failure "${BASE_ARGS[@]}" --duration 0
expect_failure "${BASE_ARGS[@]}" --option-inconnue
STATUS[INVALID_ARGUMENTS]="PASS"

# 7. Lancement du recepteur en mode test puis de l'emetteur en mode headless
log_msg "[6/8] Demarrage du recepteur en mode test..."
./scripts/receiver.sh --test > "$RECEIVER_LOG" 2>&1 &
RECEIVER_PID=$!

for (( i=0; i<50; i++ )); do
    if grep -q '^New clock:' "$RECEIVER_LOG"; then
        STATUS[RECEIVER_START]="PASS"
        break
    fi
    if ! kill -0 "$RECEIVER_PID" 2>/dev/null; then
        break
    fi
    sleep 0.1
done
[[ "${STATUS[RECEIVER_START]}" == "PASS" ]] || fail_and_exit "le recepteur n'a pas demarre dans les temps"

log_msg "[7/8] Execution de l'emetteur en mode headless (12 secondes)..."
SENDER_RC=0
timeout --kill-after=3s 25s ./scripts/sender.sh \
    --headless \
    --duration 12 \
    --output "$TEST_RECORDING" > "$SENDER_LOG" 2>&1 || SENDER_RC=$?

if grep -Fxq 'PIPELINE_STATE=PLAYING' "$SENDER_LOG"; then
    STATUS[SENDER_START]="PASS"
fi
if grep -Fxq 'EOS_RECEIVED' "$SENDER_LOG"; then
    STATUS[EOS_HANDLING]="PASS"
fi
if [[ "$SENDER_RC" -eq 0 && "${STATUS[EOS_HANDLING]}" == "PASS" ]]; then
    STATUS[CLEAN_TERMINATION]="PASS"
fi

DYN_COUNT="$(grep -c '^DYNAMIC_PROPERTY element=video_balance property=brightness value=' "$SENDER_LOG" || true)"
if [[ "$DYN_COUNT" -ge 2 ]]; then
    STATUS[DYNAMIC_PROPERTY]="PASS"
fi

RECEIVER_RC=0
wait "$RECEIVER_PID" || RECEIVER_RC=$?
RECEIVER_PID=""
if [[ "$RECEIVER_RC" -eq 0 ]] && grep -q '^Got EOS from element' "$RECEIVER_LOG"; then
    STATUS[RTP_RECEPTION]="PASS"
fi

# 8. Validation de l'enregistrement produit (inspection + decodage complet)
log_msg "[8/8] Verification du fichier enregistre ($TEST_RECORDING)..."
if [[ -s "$TEST_RECORDING" ]]; then
    STATUS[RECORDING_CREATED]="PASS"
    if timeout --kill-after=2s 10s gst-discoverer-1.0 "$TEST_RECORDING" >> "$VERIF_LOG" 2>&1; then
        PLAY_OUT="$(timeout --kill-after=2s 15s ./scripts/play-recording.sh --test "$TEST_RECORDING" 2>&1)" || PLAY_OUT=""
        printf '%s\n' "$PLAY_OUT" >> "$VERIF_LOG"
        if printf '%s\n' "$PLAY_OUT" | grep -q '^Got EOS from element'; then
            STATUS[RECORDING_DECODABLE]="PASS"
        fi
    fi
fi

for key in SENDER_START RECEIVER_START RTP_RECEPTION EOS_HANDLING \
    RECORDING_CREATED RECORDING_DECODABLE DYNAMIC_PROPERTY CLEAN_TERMINATION; do
    [[ "${STATUS[$key]}" == "PASS" ]] || fail_and_exit "le controle $key a echoue (voir artifacts/)"
done

STATUS[OVERALL]="PASS"
log_msg "Tous les controles sont passes avec succes."
