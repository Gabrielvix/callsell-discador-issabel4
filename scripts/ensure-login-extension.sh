#!/bin/bash
# Garante audit.login_extension no schema antigo do Issabel 4.
# O discador e o agent_console novos gravam/leem essa coluna no login.
set -euo pipefail

MODE="apply"
MYSQL_ARGS=()

usage() {
    echo "Uso: $0 [--check] [--defaults-extra-file FILE]"
}

while [ $# -gt 0 ]; do
    case "$1" in
        --check) MODE="check" ;;
        --defaults-extra-file)
            MYSQL_ARGS=(--defaults-extra-file="${2:-}")
            shift
            ;;
        -h|--help) usage; exit 0 ;;
        *) echo "opção desconhecida: $1" >&2; exit 1 ;;
    esac
    shift
done

mysql_cc() {
    if [ ${#MYSQL_ARGS[@]} -gt 0 ]; then
        mysql "${MYSQL_ARGS[@]}" call_center "$@"
        return
    fi
    local pwd
    pwd="$(sed -n 's/^mysqlrootpwd=//p' /etc/issabel.conf 2>/dev/null || true)"
    [ -n "$pwd" ] || { echo "mysqlrootpwd não encontrado em /etc/issabel.conf" >&2; exit 1; }
    mysql -uroot -p"$pwd" call_center "$@"
}

exists="$(mysql_cc -N -e "SHOW COLUMNS FROM audit LIKE 'login_extension';" 2>/dev/null | wc -l || true)"
if [ "${exists// /}" != "0" ]; then
    echo "[callsell] coluna audit.login_extension já existe"
    exit 0
fi

if [ "$MODE" = "check" ]; then
    echo "[callsell] [check] adicionaria audit.login_extension"
    exit 0
fi

mysql_cc -e "ALTER TABLE \`audit\` ADD COLUMN \`login_extension\` VARCHAR(80) NULL DEFAULT NULL"
echo "[callsell] coluna audit.login_extension adicionada"
