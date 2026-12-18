#!/bin/bash
# Desliga verbose/debug do arquivo full. Não mexe em CDR, CEL, queue_log nem messages.
set -euo pipefail

MODE="apply"
LOGGER_CONF="/etc/asterisk/logger_logfiles_additional.conf"

while [ $# -gt 0 ]; do
    case "$1" in
        --check) MODE="check" ;;
        -h|--help) echo "Uso: $0 [--check]"; exit 0 ;;
        *) echo "opção desconhecida: $1" >&2; exit 1 ;;
    esac
    shift
done

mysql_ast() {
    local pwd
    pwd="$(sed -n 's/^mysqlrootpwd=//p' /etc/issabel.conf 2>/dev/null || true)"
    [ -n "$pwd" ] || { echo "mysqlrootpwd não encontrado em /etc/issabel.conf" >&2; exit 1; }
    mysql -uroot -p"$pwd" asterisk "$@"
}

debug_on="$(mysql_ast -N -e "SELECT debug FROM logfile_logfiles WHERE name='full'" 2>/dev/null || true)"
verbose_on="$(mysql_ast -N -e "SELECT verbose FROM logfile_logfiles WHERE name='full'" 2>/dev/null || true)"
conf_line=""
[ -f "$LOGGER_CONF" ] && conf_line="$(grep -E '^full =>' "$LOGGER_CONF" || true)"

conf_ok=1
case "$conf_line" in
    *verbose*|*debug*) conf_ok=0 ;;
esac

if [ "$debug_on" = "off" ] && [ "$verbose_on" = "off" ] && [ "$conf_ok" = 1 ]; then
    echo "[callsell] log full já está sem verbose/debug"
    exit 0
fi

if [ "$MODE" = "check" ]; then
    echo "[callsell] [check] desligaria verbose/debug do log full"
    exit 0
fi

mysql_ast -e "UPDATE logfile_logfiles SET debug='off', verbose='off' WHERE name='full'"
if [ -f "$LOGGER_CONF" ]; then
    sed -i 's/^full => .*/full => error,notice,warning/' "$LOGGER_CONF"
fi
if command -v asterisk >/dev/null; then
    asterisk -rx "logger reload" >/dev/null || true
fi
echo "[callsell] log full limitado a error,notice,warning"
