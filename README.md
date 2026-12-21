# CallSell Discador

Pacote único para replicar no Issabel 5 (Rocky 8 / Asterisk 16) e no Issabel 4 (CentOS 7 / Asterisk 11 / PHP 5.4):

- **Discador** — patches de agressividade, preditivo, tetos de segurança, ASR=0
- **campaign_out** — campanha de saída, upload planilha/CSV, tabulação, schema
- **agent_console** — console do agente **sem popup de classificação** e sem webphone embutido
- **reciclar** — app `/reciclar` por status/tabulação

Versão do pacote: **1.5.4**. Upstream do discador no Issabel 5: `callcenter-issabel5` commit `7b1b772` (v5.5.40). No Issabel 4 o instalador copia o snapshot em `modules/dialer-files/`.

## Instalação recomendada (servidor novo / espelho)

```bash
cd /usr/src
git clone https://github.com/Gabrielvix/callsell-discador-issabel4.git
cd callsell-discador-issabel4

# Tudo: discador + módulos + cron do guard
./install.sh --all --with-cron --reiniciar

# Se o disco estiver curto, limpe logs na mesma janela:
./install.sh --all --with-cron --limpar-logs --reiniciar
```

O mesmo comando vale para Issabel 4 e Issabel 5. `--reiniciar` desloga os agentes; use fora do expediente.

Via curl (baixa o repo e aplica):

```bash
curl -fsSL https://raw.githubusercontent.com/Gabrielvix/callsell-discador-issabel4/main/install.sh \
  | bash -s -- --all --with-cron
```

Detalhes do Issabel 4: [`docs/ISSABEL4.md`](docs/ISSABEL4.md).

## Opções do `install.sh`

| Opção | Efeito |
|--------|--------|
| `--check` | Só mostra o que faria |
| `--all` / `--com-modulos` | Inclui campaign_out + agent_console + reciclar |
| `--so-modulos` | Só módulos WWW (no Issabel 4 também atualiza o snapshot do discador, por causa do login ECCP) |
| `--with-cron` | Cron do `campaign_agent_guard` (4×/min) |
| `--with-amd` | Dialplan genérico `[campaign-amd]` |
| `--reiniciar` | Reinicia `issabeldialer` (desloga agentes) |
| `--sem-mariadb-cnf` | Não instala tuning MariaDB |
| `--limpar-logs` | Limpa logs operacionais; preserva gravações e bancos CDR |
| `--rollback DIR` | Restaura backup do discador |

Só módulos:

```bash
./install.sh --so-modulos --with-cron
# ou:
bash scripts/install-modules.sh --with-cron
```

## O que os módulos trazem

| Pasta | Conteúdo |
|--------|-----------|
| `modules/campaign_out/` | Upload Spreadsheet/CSV, `paloSantoUploadGuard`, disposition, schema SQL |
| `modules/agent_console/` | Console sem webphone; popup de classificação **desligado** (`ENABLE_CALL_DISPOSITION=false`) |
| `modules/reciclar/` | App em `/reciclar` (ícone na lista de campanhas) |
| `modules/dialer-files/` | Snapshot do discador (Issabel 4 e fallback) |
| `patches/dialer/` | Série `0001`…`0008` aplicada sobre o upstream do Issabel 5 |
| `sql/` | Índices (`scripts/apply-indices.sh`) + defaults de `valor_config` |

Arquivos críticos validados na instalação dos módulos:

- `campaign_out/libs/paloSantoUploadGuard.class.php` (preview/upload)
- `campaign_out/libs/paloSantoCallDisposition.class.php` (tabulação)
- `agent_console` com DSN `mysql://asterisk:asterisk@localhost/call_center`
- `agent_console` com actions `getdispositions` / `savedisposition`
- `/reciclar/index.php`

## Login do agente

O Issabel 4 não tem o usuário MySQL `callcenter`. O pacote usa:

- `modules/agent_console/configs/default.conf.php`
- `modules/agent_console/libs/agent_console_db.php`
- fallback em `campaign_out` e no `campaign_agent_guard`

DSN: `mysql://asterisk:asterisk@localhost/call_center`

No PHP 5.4 o login ECCP também depende de:

- certificado RSA em `/etc/issabel/dialer/eccp.pem` (ECDSA quebra o handshake)
- `MultiplexServer` com fallback `STREAM_CRYPTO_METHOD_TLS_SERVER`
- `random_bytes` com fallback em `paloSantoConsola`

## Ajuste de agressividade

Em **Call Center > Configuração**:

- **Force more calls per agent** → `dialer.forzar_sobrecolocar` (padrão do pacote: **17**)
- **Overcommit** ligado
- **Predictive** ligado
- **Answering delay** → `dialer.tiempo_contestar` (padrão do pacote: **18** s, média medida até o atendimento)

Tetos (`valor_config`):

- `dialer.max_canales_globales` (padrão: **70** — subir só depois de medir áudio e CPU)
- `dialer.max_canales_default` (padrão: **70** quando a campanha tem `max_canales=0`)
- `dialer.max_originate_ciclo` (padrão: **30** originates por ciclo de ~3s)
- `dialer.factor_arranque` **5** / `dialer.min_muestras_asr` **30** (arranque frio)

O teto de 70 canais e o ciclo 30 seguram a rajada. No Asterisk 11 com 4 vCPU, 80 a 100 chamadas coincidiram com áudio mudo. O `SAFETY-CAP` corta o que passar do orçamento mesmo com fator 17. O instalador também grava buffers UDP e o jitter buffer do `chan_sip`; o `sip reload` fica para fora do pico.

`INSERT IGNORE`: se a chave já existir no servidor, o valor local permanece.

Patch `0008`: com ASR ~0% o fator **não** cai mais para 1:1; usa arranque / forzar.

## Segurança / não quebrar produção

- Backup em `/var/backups/callsell-discador*`
- Schema MySQL só **ADD** colunas/tabelas se faltarem
- Cron só se ainda não existir
- AMD só com `--with-amd` e não sobrescreve `[campaign-amd]` custom
- `dialerd.conf` local **não** é sobrescrito
- Uploads existentes de `campaign_out/tmp/uploads` são preservados
- `INSERT IGNORE` em `valor_config` não sobrescreve valor que o operador já gravou
- `campaign_agent_guard` só reativa campanha pausada automaticamente (`auto_paused_no_agent = 1`)
- Rota de saída: corrige o destino de congestionamento que o Issabel gravava vazio
- `trunkbalance` só é desativado quando o módulo está ligado **e** a tabela não tem regra
- No Issabel 4 o MariaDB **não** é reiniciado automaticamente; faça `service mariadb restart` fora do expediente depois do tuning
- O instalador cria `audit.login_extension` (login do agente no schema antigo do Issabel 4)
- O instalador desliga verbose/debug do log Asterisk `full`
- `--limpar-logs` apaga só logs; gravações, `sqlite.db` e `master.db` ficam
- Os tetos de canal 80/100, o fator 17 e o ciclo 30 são o padrão para 4 vCPU; o instalador só relata CPU, sem subir teto sozinho
- No Issabel 4 o discador desloga o agente só quando o ramal se desregistra. Falha curta de qualify (`Unreachable`) mantém o agente logado
- O console do agente soma pausa, hold e login só do agente da sessão
- `getagentactivitysummary` lê a última sessão e a última pausa pelo maior `id` do dia
- O `campaign_agent_guard` decide pela fila do Asterisk e usa ECCP só se o CLI falhar
- Desmarcar **Predictive AMD dialing** grava `predictive_amd=0`; o hidden do checkbox Issabel envia `off` e só `on` fica ligado

## O que uma instalação `--all` aplica

1. Issabel 5: patches `0001`–`0008`. Issabel 4: snapshot PHP 5.4 em `/opt/issabel/dialer`
2. Índices e defaults: overcommit ligado, 17 chamadas por agente, teto global 100, 30 originates por ciclo. Quem ainda estiver no padrão antigo (8 e 6) é atualizado; valor customizado permanece
3. `campaign_out` com `paloSantoUploadGuard` e schema de tabulação
4. `agent_console` com DSN do Issabel e classificação ao fim da chamada desligada
5. App `/reciclar`
6. Certificado TLS do ECCP (RSA no PHP < 5.6)
7. Correção do destino de congestionamento em Rotas de Saída
8. Desativação do `trunkbalance` vazio (ele dispara um PHP em toda chamada)
9. Coluna `audit.login_extension` e log `full` sem verbose/debug
10. Relatório de CPU/tetos; `--limpar-logs` se pedido

## Softphone (WebRTC)

Este pacote instala o agent console **com tabulação e sem webphone**.  
Se o cliente precisar de softphone embutido, use o módulo separado  
[`callsell-discador-modulos/webphone_webrtc`](https://github.com/Gabrielvix/callsell-discador-modulos) **depois**, ciente de que substitui o `agent_console`.

## Continuação / operação

Handoff Issabel 5: [`docs/AMANHA.md`](docs/AMANHA.md).  
Issabel 4: [`docs/ISSABEL4.md`](docs/ISSABEL4.md).
