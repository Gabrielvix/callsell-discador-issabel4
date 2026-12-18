#!/bin/bash
# Limpa logs operacionais. Não apaga gravações, sqlite.db nem master.db.
set -euo pipefail

MODE="apply"

while [ $# -gt 0 ]; do
    case "$1" in
        --check) MODE="check" ;;
        -h|--help) echo "Uso: $0 [--check]"; exit 0 ;;
        *) echo "opção desconhecida: $1" >&2; exit 1 ;;
    esac
    shift
done

ROTATE_GLOBS=(
    "/var/log/asterisk/full.[0-9]*"
    "/var/log/asterisk/full-*.gz"
    "/var/log/asterisk/messages.[0-9]*"
    "/var/log/asterisk/messages-*.gz"
    "/var/log/messages-*.gz"
    "/var/log/cron-*.gz"
    "/var/log/httpd/*-20*.gz"
    "/var/log/asterisk/issabelpbx_dbug"
)

TRUNCATE_FILES=(
    "/var/log/asterisk/full"
    "/var/log/asterisk/messages"
    "/var/log/asterisk/queue_log"
    "/var/log/asterisk/issabelpbx.log"
    "/var/log/asterisk/cdr-csv/Master.csv"
    "/var/log/messages"
    "/var/log/cron"
    "/opt/issabel/dialer/dialerd.log"
)

bytes_of() {
    local total=0 f
    for f in "$@"; do
        [ -f "$f" ] || continue
        total=$((total + $(stat -c %s "$f" 2>/dev/null || echo 0)))
    done
    echo "$total"
}

collect_rotated() {
    local g
    ROTATED=()
    for g in "${ROTATE_GLOBS[@]}"; do
        # shellcheck disable=SC2086
        for f in $g; do
            if [ -e "$f" ]; then
                ROTATED+=("$f")
            fi
        done
    done
}

collect_rotated
rotated_bytes=0
if [ ${#ROTATED[@]} -gt 0 ]; then
    rotated_bytes="$(bytes_of "${ROTATED[@]}")"
fi
live_bytes="$(bytes_of "${TRUNCATE_FILES[@]}")"
total_mb=$(( (rotated_bytes + live_bytes) / 1024 / 1024 ))

if [ "$MODE" = "check" ]; then
    echo "[callsell] [check] limparia logs (~${total_mb} MB); preserva gravações, sqlite.db e master.db"
    exit 0
fi

if [ ${#ROTATED[@]} -gt 0 ]; then
    rm -f "${ROTATED[@]}"
fi
for f in "${TRUNCATE_FILES[@]}"; do
    [ -f "$f" ] && : > "$f"
done
echo "[callsell] logs limpos (~${total_mb} MB). Gravações e bancos CDR preservados"
