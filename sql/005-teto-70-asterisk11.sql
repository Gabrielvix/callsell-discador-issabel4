-- Baixa o teto de quem ainda está no padrão 80/100 do pacote 1.5.3.
-- Neste Asterisk 11 com 4 vCPU, 80 a 100 chamadas coincidiram com áudio mudo.
-- Valor que o operador já mudou permanece.

USE call_center;

UPDATE valor_config
   SET config_value = '70'
 WHERE config_key = 'dialer.max_canales_default'
   AND config_value = '80';

UPDATE valor_config
   SET config_value = '70'
 WHERE config_key = 'dialer.max_canales_globales'
   AND config_value = '100';
