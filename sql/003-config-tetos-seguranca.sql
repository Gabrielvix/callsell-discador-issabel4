-- Tetos de segurança do discador (patches 0007/0008).
-- Evitam avalanche de originates quando max_canales da campanha é 0/NULL
-- ou quando se troca de campanha sem ASR estável.
-- Com ASR ~0% o fator usa factor_arranque / forzar_sobrecolocar (não 1:1).
-- INSERT IGNORE: não sobrescreve o que o operador já configurou.
--
-- Após upgrade de CPU para ~120–130 canais, ajuste manualmente:
--   dialer.max_canales_globales, dialer.max_canales_default, dialer.max_originate_ciclo

USE call_center;

INSERT IGNORE INTO valor_config (config_key, config_value) VALUES
    ('dialer.max_canales_default', '80'),
    ('dialer.max_canales_globales', '100'),
    ('dialer.max_originate_ciclo', '30'),
    ('dialer.factor_arranque', '5'),
    ('dialer.min_muestras_asr', '30');
