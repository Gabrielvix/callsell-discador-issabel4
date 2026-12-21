# Issabel 4 — replicar o CallSell Discador

Referência validada em CentOS 7 / PHP 5.4.16 / Asterisk 11 / MariaDB 5.5 / Issabel 4, com login de agente e discagem em produção.

## Instalar

```bash
cd /usr/src
git clone https://github.com/Gabrielvix/callsell-discador-issabel4.git
cd callsell-discador-issabel4
./install.sh --check --all --with-cron --limpar-logs
./install.sh --all --with-cron --limpar-logs --reiniciar
```

`--reiniciar` desloga os agentes. O MariaDB não reinicia sozinho no Issabel 4:

```bash
service mariadb restart
service issabeldialer restart
```

## O que o instalador faz no Issabel 4

1. Detecta Issabel 4 e copia `modules/dialer-files/` para `/opt/issabel/dialer`, preservando `dialerd.conf`.
2. Aplica índices com `scripts/apply-indices.sh` (MariaDB 5.5 não aceita `ADD INDEX IF NOT EXISTS`).
3. Instala `campaign_out`, `agent_console` e `/reciclar`.
4. Gera certificado ECCP **RSA**. PHP 5.4 falha o TLS com ECDSA. Se já existir certificado ECDSA, ele é regenerado.
5. Instala o cron do `campaign_agent_guard`.
6. Corrige o destino de congestionamento em `page.routing.php`.
7. Cria `audit.login_extension` se o schema antigo não tiver a coluna.
8. Desliga verbose/debug do log Asterisk `full`.
9. Relata CPU e tetos; com `--limpar-logs` limpa logs sem apagar gravações.

## Login do agente

O console autentica no MySQL e no ECCP (porta 20005, TLS).

| Item | Valor no pacote |
|---|---|
| DSN | `mysql://asterisk:asterisk@localhost/call_center` |
| ECCP | TLS na 20005 |
| Certificado | RSA-2048 em `/etc/issabel/dialer/eccp.pem` |
| Guard | só reativa campanha com `auto_paused_no_agent = 1` |

Arquivos:

- `modules/agent_console/configs/default.conf.php`
- `modules/agent_console/libs/agent_console_db.php`
- `modules/agent_console/libs/paloSantoConsola.class.php` (fallback de `random_bytes`)
- `modules/dialer-files/MultiplexServer.class.php` (TLS no PHP 5.4)
- `modules/dialer-files/eccp-cert.sh`

Checagem rápida depois da instalação:

```bash
php -r '$c=stream_context_create(["ssl"=>["verify_peer"=>false,"verify_peer_name"=>false,"allow_self_signed"=>true]]); $fp=@stream_socket_client("tls://127.0.0.1:20005",$e,$s,5,STREAM_CLIENT_CONNECT,$c); echo $fp?"ECCP TLS OK\n":"ECCP TLS FAIL\n";'
grep cadena_dsn /var/www/html/modules/agent_console/configs/default.conf.php
openssl x509 -in /etc/issabel/dialer/eccp.pem -noout -text | grep 'Public Key Algorithm'
```

O algoritmo esperado no Issabel 4 é `rsaEncryption`.

## Schema do login

O snapshot do discador grava `audit.login_extension`. No Issabel 4 antigo essa coluna não existe; o instalador executa:

```sql
ALTER TABLE audit ADD COLUMN login_extension VARCHAR(80) NULL DEFAULT NULL;
```

Sem ela o login do agente falha ao gravar a auditoria.

## Agressividade

`INSERT IGNORE` não sobrescreve `valor_config` já existente. Servidor novo recebe os padrões do pacote (fator 17, overcommit e preditivo ligados, teto global 70, teto padrão 70, 30 originates por ciclo, answering delay 18 s). O SQL `004` sobe para 17 e 30 somente quem ainda estiver no padrão antigo 8 e 6. O SQL `005` baixa para 70 somente quem ainda estiver no teto 80/100. Valor que o operador já mudou permanece.

No Issabel 4 o logout automático ocorre só no desregistro do ramal. `Unreachable` de qualify não desloga o agente. Essa correção entra no restart do discador.

Se o `Park` do hold falhar depois que o agente já saiu da chamada, o processo AMI não cai. O `Park` do Asterisk 11 ainda exige `Channel2`; essa correção de hold não entra neste pacote.

O instalador grava `/etc/sysctl.d/99-callsell-voip.conf` e, se `sip_general_custom.conf` estiver livre, o jitter buffer adaptativo com `rtpkeepalive=5`. O `sip reload` não é feito durante a instalação. Codec do ramal e do tronco precisa ficar igual nos dois lados; neste servidor o alinhamento foi alaw porque a rota ativa negociava esse codec.

## Backup

A instalação grava:

- `/var/backups/callsell-discador/<data>/`
- `/var/backups/callsell-discador-modules-<data>/`
