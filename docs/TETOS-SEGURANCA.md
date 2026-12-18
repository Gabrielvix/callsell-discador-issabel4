# Tetos de segurança do discador (v1.2.0 / patch 0007)

## Problema (27/11/2026 ~10:42)

Ao trocar da campanha 2 (`max_canales=0`) para a campanha 7 (`max_canales=0`),
o discador originou milhares de Locals em minutos: ~1100 canais, load ~40,
agentes ociosos, filas vazias.

Causa:

1. `max_canales = 0` era tratado como **ilimitado** (`PHP_INT_MAX`) → channel
   budget desligado.
2. O agent budget só descontava chamadas `esperando_contestar` (antes do
   OriginateResponse). Locals já no dialplan (`macro-user-callerid` /
   `trunkbalance`) **não entravam na conta** → o preditivo achava a fila
   “vazia” e disparava de novo.
3. Campanha nova com ASR catastrófico + `forzar_sobrecolocar` alto amplificava.

Trocar de campanha é operação normal do cliente; o sistema precisa sobreviver.

## Proteções

| Chave | Padrão | Função |
|---|---|---|
| `dialer.max_canales_default` | 80 | Substitui `max_canales=0/NULL` da campanha |
| `dialer.max_canales_globales` | 100 | Teto absoluto somando todas as campanhas ativas |
| `dialer.max_originate_ciclo` | 6 | Máx. originates novos por campanha por ciclo (~3s) |
| `dialer.factor_arranque` | 5 | Fator máximo até haver ASR estável |
| `dialer.min_muestras_asr` | 30 | Amostras (30 min) para liberar o fator completo |

Orçamento efetivo por ciclo:

```
min(agent_budget, channel_budget, max_originate_ciclo, global_restante)
```

onde `agent_budget = ceil((agentes+preditivo) * fator) - max(pending, ativas)`.

Quando um teto corta originates, o log registra (no máx. 1×/15s):

```
WARN: SAFETY-CAP campaign=… wanted=… allowed=… in_flight=…
```

## Várias campanhas ao mesmo tempo

Os tetos **não somam sem freio**. Com N campanhas ativas:

| Camada | Escopo | Efeito |
|---|---|---|
| `max_canales` / `max_canales_default` | por campanha | cada uma ≤ seu teto (80 se estiver 0) |
| `max_originate_ciclo` | por campanha / ciclo | até 20 originates novos cada |
| `max_canales_globales` | **todas juntas** | ativas₁ + ativas₂ + … ≤ **100** (padrão) |

No início de cada ciclo (~3s):

```
restante_global = max_canales_globales − Σ(ativas de todas as campanhas)
```

Cada campanha só coloca `min(seu orçamento, restante_global)` e **consome** esse
cupo; a seguinte usa o que sobrou. Por isso 3 × 80 **não** vira 240 canais —
o global segura o total e impede avalanche.

**Nuance de fairness:** no mesmo ciclo, a ordem do `foreach` favorece quem
processa primeiro no cupo *novo*. No ciclo seguinte as ativas de todas já
entram na soma, então o saldo se equilibra.

### Quando ajustar (clientes multi-campanha)

Sintoma típico: várias campanhas ativas, agentes ociosos demais, e
`SAFETY-CAP` frequente com `global_budget` baixo / `allowed` << `wanted`,
enquanto `channel_budget` ainda tem folga.

1. **Por campanha (preferível):** preencher `max_canales` na UI com a cota
   real daquela lista/tronco (ex.: 40 + 40 + 40).
2. **Global:** subir `dialer.max_canales_globales` para caber a soma
   esperada, sem passar da capacidade do tronco/servidor.
3. **CPS:** se o `SAFETY-CAP` citar só `max_ciclo` e o global ainda tiver
   folga, e o tronco estiver entregando, subir `dialer.max_originate_ciclo`
   acima de 6 — afeta o *ritmo* de originates, não o teto em voo. Em tronco
   com interworking ou congestionamento, ciclo acima de 6 aumentou tentativa
   e derrubou atendimento.

Regra prática de dimensionamento:

```
global ≈ min(capacidade_tronco_canais, soma(max_canales das campanhas ativas))
```

Exemplos:

| Cenário | max_canales (por camp.) | global sugerido |
|---|---|---|
| 1 campanha, ~7–10 agentes, ASR ~8% | 80 (default) ou 80 na UI | 100 |
| 2 campanhas, ~5 agentes cada | 50 + 50 | 100–120 |
| 3 campanhas médias | 40 + 40 + 40 | 120–150 |
| Tronco limitado a 60 canais | cotas que somem ≤ 60 | **60** (não acima do tronco) |

Não desligar o teto (`0` / valor absurdo). Se o tronco satura
(`all-circuits-busy`), baixar global/CPS; subir só mascara congestão.

## Operação — comandos de ajuste

Ajuste fino **sem reiniciar** (o discador relê `valor_config` no ciclo de
config; vale em segundos / poucos ciclos):

```bash
# Ver valores atuais
mysql call_center -e "SELECT config_key,config_value FROM valor_config WHERE config_key LIKE 'dialer.max%' OR config_key IN ('dialer.factor_arranque','dialer.min_muestras_asr','dialer.forzar_sobrecolocar')"

# Subir teto global (ex.: cliente com 3 campanhas)
mysql call_center -e "UPDATE valor_config SET config_value='150' WHERE config_key='dialer.max_canales_globales'"

# Ritmo de originates por ciclo (CPS)
mysql call_center -e "UPDATE valor_config SET config_value='6' WHERE config_key='dialer.max_originate_ciclo'"

# Default quando a campanha tem max_canales=0
mysql call_center -e "UPDATE valor_config SET config_value='60' WHERE config_key='dialer.max_canales_default'"
```

Ver se o freio está atuando:

```bash
grep SAFETY-CAP /opt/issabel/dialer/dialerd.log | tail -20
```

Interpretar o WARN:

- `max_ciclo` = allowed → freio de **CPS** (ritmo).
- `global_budget` baixo / allowed igual ao global → freio **multi-campanha**.
- `channel_budget` baixo → freio do **max_canales** daquela campanha (ou default).

Código novo (patch 0007) exige `systemctl restart issabeldialer` (desloga
agentes). Só mudar `valor_config` **não** precisa reiniciar.

Continua recomendado preencher `max_canales` na campanha com o teto real;
o `max_canales_default` só cobre o caso “0 = esqueceram de configurar”.

## O que NÃO resolve sozinho

- Capacidade/CPS do tronco Ultracom (`all-circuits-busy`).
- Polling lento de `campaign_monitoring` (slow log).
- Gargalo de dialplan (`trunkbalance.php`) sob CPS alto demais.
