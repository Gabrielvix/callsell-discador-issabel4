#!/bin/bash
# CallSell — instala campaign_out + agent_console (tabulação) + reciclar
# Chamado por install.sh --com-modulos / --all, ou standalone:
#   bash scripts/install-modules.sh [--with-cron] [--with-amd] [--check]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
WWW_ROOT="${WWW_ROOT:-/var/www/html}"
ASTERISK_CUSTOM="${ASTERISK_CUSTOM:-/etc/asterisk/extensions_custom.conf}"
BACKUP_ROOT="/var/backups/callsell-discador-modules-$(date +%Y%m%d%H%M%S)"
MARKER_BEGIN="; BEGIN CALLSELL CAMPAIGN_AMD DO NOT REMOVE THIS LINE"
MARKER_END="; END CALLSELL CAMPAIGN_AMD DO NOT REMOVE THIS LINE"

WITH_CRON=0
WITH_AMD=0
WITH_SCHEMA=1
MODE="apply"

log()  { echo -e "\033[1;32m[callsell-modulos]\033[0m $*"; }
warn() { echo -e "\033[1;33m[callsell-modulos] AVISO:\033[0m $*" >&2; }
die()  { echo -e "\033[1;31m[callsell-modulos] ERRO:\033[0m $*" >&2; exit 1; }

parse_args() {
    while [ $# -gt 0 ]; do
        case "$1" in
            --with-cron) WITH_CRON=1 ;;
            --with-amd) WITH_AMD=1 ;;
            --skip-schema) WITH_SCHEMA=0 ;;
            --check) MODE="check" ;;
            -h|--help)
                echo "Uso: $0 [--check] [--with-cron] [--with-amd] [--skip-schema]"
                exit 0
                ;;
            *) die "opção desconhecida: $1" ;;
        esac
        shift
    done
}

require_root() { [ "$(id -u)" -eq 0 ] || die "execute como root"; }
require_issabel() {
    [ -d "$WWW_ROOT/modules" ] || die "Issabel não encontrado em $WWW_ROOT"
    [ -d "$PKG_DIR/modules/campaign_out" ] || die "pacote incompleto: modules/campaign_out"
    [ -d "$PKG_DIR/modules/agent_console" ] || die "pacote incompleto: modules/agent_console"
    [ -d "$PKG_DIR/modules/reciclar" ] || die "pacote incompleto: modules/reciclar"
    command -v mysql >/dev/null || die "mysql CLI não encontrado"
    [ -f /etc/issabel.conf ] || die "/etc/issabel.conf não encontrado"
}

mysql_root() {
    local pwd
    pwd="$(sed -n 's/^mysqlrootpwd=//p' /etc/issabel.conf 2>/dev/null || true)"
    [ -n "$pwd" ] || die "mysqlrootpwd não encontrado em /etc/issabel.conf"
    mysql -uroot -p"$pwd" "$@"
}

cc_mysql() { mysql_root call_center "$@"; }

backup_path() {
    local src="$1"
    local dst="$BACKUP_ROOT${src}"
    mkdir -p "$(dirname "$dst")"
    [ -e "$src" ] && cp -a "$src" "$dst"
}

install_tree() {
    local src="$1" dest="$2" label="$3"
    [ -d "$src" ] || die "fonte ausente: $src"
    if [ "$MODE" = "check" ]; then
        log "[check] instalaria $label → $dest"
        return
    fi
    log "Instalando $label → $dest"
    mkdir -p "$BACKUP_ROOT"
    if [ -d "$dest" ]; then
        backup_path "$dest"
    fi
    mkdir -p "$(dirname "$dest")"
    # Preserva uploads da campaign_out
    local preserve=""
    if [ "$label" = "campaign_out" ] && [ -d "$dest/tmp/uploads" ]; then
        preserve="$(mktemp -d)"
        cp -a "$dest/tmp/uploads/." "$preserve/" 2>/dev/null || true
    fi
    rm -rf "$dest"
    cp -a "$src" "$dest"
    if [ -n "$preserve" ]; then
        mkdir -p "$dest/tmp/uploads"
        cp -a "$preserve/." "$dest/tmp/uploads/" 2>/dev/null || true
        rm -rf "$preserve"
    fi
    chown -R asterisk:asterisk "$dest"
    find "$dest" -type d -exec chmod 755 {} \;
    find "$dest" -type f -exec chmod 644 {} \;
}

ensure_column() {
    local table="$1" column="$2" alter_sql="$3"
    local exists
    exists="$(cc_mysql -N -e "SHOW COLUMNS FROM \`${table}\` LIKE '${column}';" 2>/dev/null | wc -l || true)"
    if [ "${exists// /}" = "0" ]; then
        log "Adicionando ${table}.${column}..."
        cc_mysql -e "$alter_sql" || warn "Falha ao adicionar ${table}.${column}"
    else
        log "Coluna ${table}.${column} já existe"
    fi
}

install_schema() {
    [ "$WITH_SCHEMA" = 1 ] || { log "Schema pulado (--skip-schema)"; return; }
    if [ "$MODE" = "check" ]; then
        log "[check] aplicaria schema call_center (idempotente, inclui audit.login_extension)"
        return
    fi
    local sqlf="$PKG_DIR/modules/campaign_out/setup/sql/01_call_center_schema.sql"
    [ -f "$sqlf" ] || die "SQL ausente: $sqlf"
    log "Aplicando schema call_center..."
    cc_mysql < "$sqlf"

    ensure_column campaign retry_after_seconds \
        "ALTER TABLE \`campaign\` ADD COLUMN \`retry_after_seconds\` INT(10) UNSIGNED NOT NULL DEFAULT 60"
    ensure_column campaign pause_if_no_available_agent \
        "ALTER TABLE \`campaign\` ADD COLUMN \`pause_if_no_available_agent\` TINYINT(1) UNSIGNED NOT NULL DEFAULT 1"
    ensure_column campaign auto_paused_no_agent \
        "ALTER TABLE \`campaign\` ADD COLUMN \`auto_paused_no_agent\` TINYINT(1) UNSIGNED NOT NULL DEFAULT 0"
    ensure_column campaign predictive_amd \
        "ALTER TABLE \`campaign\` ADD COLUMN \`predictive_amd\` TINYINT(1) UNSIGNED NOT NULL DEFAULT 0"
    ensure_column campaign enable_amd \
        "ALTER TABLE \`campaign\` ADD COLUMN \`enable_amd\` TINYINT(1) UNSIGNED NOT NULL DEFAULT 0"
    ensure_column campaign outbound_context \
        "ALTER TABLE \`campaign\` ADD COLUMN \`outbound_context\` VARCHAR(80) NULL DEFAULT NULL"
    ensure_column campaign max_calls_per_trunk \
        "ALTER TABLE \`campaign\` ADD COLUMN \`max_calls_per_trunk\` INT(10) UNSIGNED NOT NULL DEFAULT 1"
    ensure_column campaign id_url2 \
        "ALTER TABLE \`campaign\` ADD COLUMN \`id_url2\` INT(10) UNSIGNED NULL DEFAULT NULL"
    ensure_column campaign id_url3 \
        "ALTER TABLE \`campaign\` ADD COLUMN \`id_url3\` INT(10) UNSIGNED NULL DEFAULT NULL"

    local has_entry_table
    has_entry_table="$(cc_mysql -N -e "SHOW TABLES LIKE 'campaign_entry';" 2>/dev/null | wc -l || true)"
    if [ "${has_entry_table// /}" != "0" ]; then
        ensure_column campaign_entry id_url2 \
            "ALTER TABLE \`campaign_entry\` ADD COLUMN \`id_url2\` INT(10) UNSIGNED NULL DEFAULT NULL"
        ensure_column campaign_entry id_url3 \
            "ALTER TABLE \`campaign_entry\` ADD COLUMN \`id_url3\` INT(10) UNSIGNED NULL DEFAULT NULL"
    fi

    ensure_column calls disposition_code \
        "ALTER TABLE \`calls\` ADD COLUMN \`disposition_code\` VARCHAR(32) NULL DEFAULT NULL"
    ensure_column calls disposition_note \
        "ALTER TABLE \`calls\` ADD COLUMN \`disposition_note\` TEXT NULL"
    ensure_column calls disposition_at \
        "ALTER TABLE \`calls\` ADD COLUMN \`disposition_at\` DATETIME NULL DEFAULT NULL"
    ensure_column calls disposition_agent \
        "ALTER TABLE \`calls\` ADD COLUMN \`disposition_agent\` VARCHAR(64) NULL DEFAULT NULL"
    ensure_column audit login_extension \
        "ALTER TABLE \`audit\` ADD COLUMN \`login_extension\` VARCHAR(80) NULL DEFAULT NULL"

    local has_entry
    has_entry="$(cc_mysql -N -e "SHOW TABLES LIKE 'call_entry';" 2>/dev/null | wc -l || true)"
    if [ "${has_entry// /}" != "0" ]; then
        ensure_column call_entry disposition_code \
            "ALTER TABLE \`call_entry\` ADD COLUMN \`disposition_code\` VARCHAR(32) NULL DEFAULT NULL"
        ensure_column call_entry disposition_note \
            "ALTER TABLE \`call_entry\` ADD COLUMN \`disposition_note\` TEXT NULL"
        ensure_column call_entry disposition_at \
            "ALTER TABLE \`call_entry\` ADD COLUMN \`disposition_at\` DATETIME NULL DEFAULT NULL"
        ensure_column call_entry disposition_agent \
            "ALTER TABLE \`call_entry\` ADD COLUMN \`disposition_agent\` VARCHAR(64) NULL DEFAULT NULL"
    fi

    # Garante tmp uploads gravável
    mkdir -p "$WWW_ROOT/modules/campaign_out/tmp/uploads"
    chown -R asterisk:asterisk "$WWW_ROOT/modules/campaign_out/tmp"
    chmod 750 "$WWW_ROOT/modules/campaign_out/tmp" "$WWW_ROOT/modules/campaign_out/tmp/uploads" 2>/dev/null || true

    # Scripts do guard
    [ -f "$WWW_ROOT/modules/campaign_out/bin/campaign_agent_guard.php" ] && \
        chmod 755 "$WWW_ROOT/modules/campaign_out/bin/campaign_agent_guard.php"
    [ -f "$WWW_ROOT/modules/campaign_out/bin/campaign_agent_guard_trigger.php" ] && \
        chmod 755 "$WWW_ROOT/modules/campaign_out/bin/campaign_agent_guard_trigger.php"

    log "Schema OK"
}

ensure_cron() {
    [ "$WITH_CRON" = 1 ] || return 0
    if [ "$MODE" = "check" ]; then
        log "[check] instalaria cron campaign_agent_guard"
        return
    fi
    log "Instalando cron do campaign_agent_guard (se ainda não existir)..."
    local tmp existing
    tmp="$(mktemp)"
    crontab -l 2>/dev/null > "$tmp" || true
    existing="$(grep -c 'campaign_agent_guard.php' "$tmp" || true)"
    if [ "${existing// /}" = "0" ]; then
        {
            echo "# Callsell campaign_agent_guard (a cada 15s via offsets)"
            echo '* * * * * /usr/bin/php /var/www/html/modules/campaign_out/bin/campaign_agent_guard.php >/dev/null 2>&1'
            echo '* * * * * sleep 15 && /usr/bin/php /var/www/html/modules/campaign_out/bin/campaign_agent_guard.php >/dev/null 2>&1'
            echo '* * * * * sleep 30 && /usr/bin/php /var/www/html/modules/campaign_out/bin/campaign_agent_guard.php >/dev/null 2>&1'
            echo '* * * * * sleep 45 && /usr/bin/php /var/www/html/modules/campaign_out/bin/campaign_agent_guard.php >/dev/null 2>&1'
        } >> "$tmp"
        crontab "$tmp"
        log "Cron instalado (4x/min)"
    else
        log "Cron já existe — não alterado"
    fi
    rm -f "$tmp"
}

install_amd() {
    [ "$WITH_AMD" = 1 ] || return 0
    local fragment="$PKG_DIR/modules/campaign_out/setup/dialplan/campaign_amd.conf"
    [ -f "$fragment" ] || die "Dialplan AMD ausente: $fragment"
    if [ "$MODE" = "check" ]; then
        log "[check] instalaria dialplan [campaign-amd]"
        return
    fi
    if grep -q '^\[campaign-amd\]' "$ASTERISK_CUSTOM" 2>/dev/null && ! grep -qF "$MARKER_BEGIN" "$ASTERISK_CUSTOM" 2>/dev/null; then
        warn "Já existe [campaign-amd] fora do bloco Callsell — não sobrescrevendo"
        return
    fi
    log "Injetando dialplan [campaign-amd]..."
    [ -f "$ASTERISK_CUSTOM" ] || touch "$ASTERISK_CUSTOM"
    backup_path "$ASTERISK_CUSTOM"
    local tmp
    tmp="$(mktemp)"
    awk -v begin="$MARKER_BEGIN" -v end="$MARKER_END" '
        $0 == begin {skip=1; next}
        $0 == end {skip=0; next}
        !skip {print}
    ' "$ASTERISK_CUSTOM" > "$tmp"
    {
        cat "$tmp"
        echo ""
        cat "$fragment"
        echo ""
    } > "$ASTERISK_CUSTOM"
    rm -f "$tmp"
    chown asterisk:asterisk "$ASTERISK_CUSTOM" 2>/dev/null || true
    chmod 664 "$ASTERISK_CUSTOM" 2>/dev/null || true
    if command -v asterisk >/dev/null; then
        asterisk -rx "dialplan reload" >/dev/null || warn "Falha ao recarregar dialplan"
    fi
}

clear_cache() {
    [ "$MODE" = "check" ] && return 0
    find "$WWW_ROOT/templates_c" -type f \( -name '*campaign*' -o -name '*agent*' \) -delete 2>/dev/null || true
    find "$WWW_ROOT/var/templates_c" -type f \( -name '*campaign*' -o -name '*agent*' \) -delete 2>/dev/null || true
}

verify_required_files() {
    local missing=0
    local f
    for f in \
        "$WWW_ROOT/modules/campaign_out/libs/paloSantoUploadGuard.class.php" \
        "$WWW_ROOT/modules/campaign_out/libs/paloSantoCallDisposition.class.php" \
        "$WWW_ROOT/modules/agent_console/index.php" \
        "$WWW_ROOT/reciclar/index.php"
    do
        if [ "$MODE" = "check" ]; then
            local src
            case "$f" in
                *UploadGuard*) src="$PKG_DIR/modules/campaign_out/libs/paloSantoUploadGuard.class.php" ;;
                *CallDisposition*) src="$PKG_DIR/modules/campaign_out/libs/paloSantoCallDisposition.class.php" ;;
                *agent_console*) src="$PKG_DIR/modules/agent_console/index.php" ;;
                *reciclar*) src="$PKG_DIR/modules/reciclar/index.php" ;;
            esac
            [ -f "$src" ] || { warn "faltando no pacote: $src"; missing=1; }
            continue
        fi
        [ -f "$f" ] || { warn "faltando após install: $f"; missing=1; }
    done
    local js
    if [ "$MODE" = "check" ]; then
        js="$PKG_DIR/modules/agent_console/themes/default/js/javascript.js"
    else
        js="$WWW_ROOT/modules/agent_console/themes/default/js/javascript.js"
    fi
    if [ -f "$js" ] && grep -q 'ENABLE_CALL_DISPOSITION = false' "$js"; then
        log "classificação no agent console desligada (ENABLE_CALL_DISPOSITION=false)"
    else
        warn "javascript.js sem ENABLE_CALL_DISPOSITION=false — o popup de classificação pode voltar"
        missing=1
    fi
    local dsn_conf dsn_db
    if [ "$MODE" = "check" ]; then
        dsn_conf="$PKG_DIR/modules/agent_console/configs/default.conf.php"
        dsn_db="$PKG_DIR/modules/agent_console/libs/agent_console_db.php"
    else
        dsn_conf="$WWW_ROOT/modules/agent_console/configs/default.conf.php"
        dsn_db="$WWW_ROOT/modules/agent_console/libs/agent_console_db.php"
    fi
    if grep -q 'callcenter:callcenter@localhost/call_center' "$dsn_conf" "$dsn_db" 2>/dev/null; then
        warn "agent_console ainda usa DSN callcenter:callcenter — login do agente quebra no Issabel 4"
        missing=1
    elif grep -q 'asterisk:asterisk@localhost/call_center' "$dsn_conf" && grep -q 'asterisk:asterisk@localhost/call_center' "$dsn_db"; then
        log "DSN do agent_console: asterisk:asterisk (Issabel 4)"
    else
        warn "DSN do agent_console não encontrado — login do agente pode falhar"
        missing=1
    fi
    [ "$missing" = 0 ] || die "instalação incompleta — arquivos obrigatórios ausentes"
    log "Arquivos críticos OK (UploadGuard, disposition, agent_console, reciclar)"
}

main() {
    parse_args "$@"
    require_root
    require_issabel
    log "modo=$MODE cron=$WITH_CRON amd=$WITH_AMD schema=$WITH_SCHEMA"

    install_tree "$PKG_DIR/modules/campaign_out" "$WWW_ROOT/modules/campaign_out" "campaign_out"
    install_tree "$PKG_DIR/modules/agent_console" "$WWW_ROOT/modules/agent_console" "agent_console"
    install_tree "$PKG_DIR/modules/reciclar" "$WWW_ROOT/reciclar" "reciclar"

    install_schema
    ensure_cron
    install_amd
    clear_cache
    verify_required_files

    if [ "$MODE" != "check" ]; then
        cat <<EOF

============================================================
 CallSell módulos — instalado
============================================================
 campaign_out..: $WWW_ROOT/modules/campaign_out
 agent_console.: $WWW_ROOT/modules/agent_console  (tabulação, sem webphone)
 reciclar......: $WWW_ROOT/reciclar
 Backup........: $BACKUP_ROOT
============================================================
EOF
    fi
}

main "$@"
