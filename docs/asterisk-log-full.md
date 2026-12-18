# Log Asterisk `full` — redução de verbose/debug

O `install.sh` 1.5.1 aplica isto automaticamente (`scripts/tune-asterisk-logger.sh`).
Corta ~1 GB/dia de linhas `Executing` do dialplan.

**Não afeta** CDR, CEL, `queue_log`, fail2ban (`messages`) nem relatórios do call center.

## O que mudou

- Tabela `asterisk.logfile_logfiles`: no arquivo `full`, `debug=off` e `verbose=off`.
- Arquivo gerado: `/etc/asterisk/logger_logfiles_additional.conf` → `full => error,notice,warning`.
- Reload: `asterisk -rx "logger reload"` (sem derrubar canais).

Backup do conf anterior:

`/var/backups/callsell-discador/20261126-182936/logger_logfiles_additional.conf.orig`

## Reaplicar (se um Apply Config reverter)

```bash
mysql asterisk -e "UPDATE logfile_logfiles SET debug='off', verbose='off' WHERE name='full'"
# Pela UI: Settings → Asterisk Logfile Settings → full → desmarcar verbose/debug → Apply
# Ou editar logger_logfiles_additional.conf e:
asterisk -rx "logger reload"
```

## Religar temporariamente para debug de uma chamada

Na UI, marcar `verbose` no `full`, Apply, investigar, e desligar de novo.
