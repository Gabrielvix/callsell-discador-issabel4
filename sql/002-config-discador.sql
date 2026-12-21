-- Valores padrão do discador. INSERT IGNORE: não sobrescreve o que o operador já configurou.
-- dialer.forzar_sobrecolocar = máximo de chamadas simultâneas por agente livre
-- (0 ou 1 mantém o teto histórico de 5). Ajustável em Call Center > Configuração.
-- dialer.predictivo = previsão de agentes por liberar (patch 0006), com confiança dialer.qos.

USE call_center;

INSERT IGNORE INTO valor_config (config_key, config_value) VALUES
    ('dialer.overcommit', '1'),
    ('dialer.forzar_sobrecolocar', '17'),
    ('dialer.predictivo', '1'),
    ('dialer.tiempo_contestar', '18');
