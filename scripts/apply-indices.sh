#!/bin/bash
# Cria índices do discador se ainda não existirem. Compatível com MariaDB 5.5+.
set -euo pipefail

MYSQL_CMD=(mysql)
if [ "${1:-}" != "" ]; then
    MYSQL_CMD=(mysql --defaults-extra-file="$1")
fi

index_exists() {
    local name="$1"
    local n
    n="$("${MYSQL_CMD[@]}" -N -B call_center -e \
        "SELECT COUNT(*) FROM information_schema.statistics
         WHERE table_schema='call_center' AND table_name='calls' AND index_name='${name}'")"
    [ "${n:-0}" != "0" ]
}

add_index() {
    local name="$1" cols="$2"
    if index_exists "$name"; then
        echo "[callsell] índice já existe: $name"
        return 0
    fi
    echo "[callsell] criando índice $name ($cols)"
    "${MYSQL_CMD[@]}" call_center -e "ALTER TABLE calls ADD INDEX \`${name}\` (${cols})"
}

add_index idx_cs_status_originate "status, datetime_originate"
add_index idx_cs_campaign_status "id_campaign, status, end_time"
add_index idx_cs_campaign_fecha "id_campaign, fecha_llamada"
add_index idx_cs_agent "agent, id_campaign"
add_index idx_cs_campaign_next "id_campaign, date_init, retries, id"

"${MYSQL_CMD[@]}" call_center -e "ANALYZE TABLE calls" >/dev/null
echo "[callsell] índices OK"
