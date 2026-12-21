#!/bin/bash
# Instala buffers UDP e o jitter buffer do chan_sip. Não reinicia Asterisk nem o discador.
set -euo pipefail

MODE="apply"
PKG_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SYSCTL_DEST="/etc/sysctl.d/99-callsell-voip.conf"
SIP_CUSTOM="/etc/asterisk/sip_general_custom.conf"

while [ $# -gt 0 ]; do
    case "$1" in
        --check) MODE="check" ;;
        -h|--help) echo "Uso: $0 [--check]"; exit 0 ;;
        *) echo "opção desconhecida: $1" >&2; exit 1 ;;
    esac
    shift
done

if [ "$MODE" = "check" ]; then
    echo "[callsell] [check] instalaria $SYSCTL_DEST e o jitter buffer em $SIP_CUSTOM"
    exit 0
fi

install -m 0644 "$PKG_DIR/conf/sysctl/99-callsell-voip.conf" "$SYSCTL_DEST"
sysctl -p "$SYSCTL_DEST" >/dev/null

if [ ! -f "$SIP_CUSTOM" ] || grep -q 'CallSell:' "$SIP_CUSTOM" || ! grep -qE '^[^;]' "$SIP_CUSTOM"; then
    install -m 0644 "$PKG_DIR/conf/asterisk/sip_general_custom.conf" "$SIP_CUSTOM"
    chown asterisk:asterisk "$SIP_CUSTOM" 2>/dev/null || true
    echo "[callsell] jitter buffer gravado em $SIP_CUSTOM; aplique com: asterisk -rx 'sip reload'"
else
    echo "[callsell] $SIP_CUSTOM já tem ajuste local; jitter buffer do pacote não foi sobrescrito" >&2
fi
