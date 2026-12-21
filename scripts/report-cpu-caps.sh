#!/bin/bash
# Relata CPU e tetos do discador. Não altera valor_config.
set -euo pipefail

cpus="$(nproc 2>/dev/null || echo 1)"
load="$(awk '{print $1}' /proc/loadavg)"

mysql_cc() {
    local pwd
    pwd="$(sed -n 's/^mysqlrootpwd=//p' /etc/issabel.conf 2>/dev/null || true)"
    [ -n "$pwd" ] || return 0
    mysql -uroot -p"$pwd" -N call_center "$@"
}

cfg() {
    mysql_cc -e "SELECT config_value FROM valor_config WHERE config_key='$1'" 2>/dev/null || true
}

default_cap="$(cfg dialer.max_canales_default)"
global_cap="$(cfg dialer.max_canales_globales)"
ciclo_cap="$(cfg dialer.max_originate_ciclo)"
[ -n "$default_cap" ] || default_cap=80
[ -n "$global_cap" ] || global_cap=100
[ -n "$ciclo_cap" ] || ciclo_cap=6

echo "[callsell] CPU=${cpus} load=${load} tetos default=${default_cap} global=${global_cap} ciclo=${ciclo_cap}"

if [ "$cpus" -le 4 ]; then
    echo "[callsell] 4 vCPU ou menos: manter teto global <= 100 e default <= 80"
    if [ "$global_cap" -gt 100 ] 2>/dev/null; then
        echo "[callsell] AVISO: max_canales_globales=${global_cap} está alto para ${cpus} vCPU" >&2
    fi
elif [ "$cpus" -ge 8 ]; then
    echo "[callsell] ${cpus} vCPU: canais 80/100 e ciclo 30 são o padrão; subir teto só depois de medir pico de canais"
else
    echo "[callsell] ${cpus} vCPU: manter canais 80/100 e ciclo 30 até medir carga real"
fi
