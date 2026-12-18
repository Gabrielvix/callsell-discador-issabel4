-- Índices para as consultas quentes do discador e do monitoramento.
-- A aplicação idempotente (MariaDB 5.5 / 10.x) fica em scripts/apply-indices.sh.
-- Este arquivo permanece como documentação das chaves criadas.

-- idx_cs_status_originate (status, datetime_originate)
-- idx_cs_campaign_status (id_campaign, status, end_time)
-- idx_cs_campaign_fecha (id_campaign, fecha_llamada)
-- idx_cs_agent (agent, id_campaign)
-- idx_cs_campaign_next (id_campaign, date_init, retries, id)
