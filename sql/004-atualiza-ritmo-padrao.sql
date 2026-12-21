-- Atualiza só quem ainda está no padrão antigo do pacote (fator 8, ciclo 6).
-- Valor que o operador já mudou permanece.
-- Servidor novo recebe 17 e 30 pelos INSERT IGNORE de 002 e 003.

USE call_center;

UPDATE valor_config
   SET config_value = '17'
 WHERE config_key = 'dialer.forzar_sobrecolocar'
   AND config_value = '8';

UPDATE valor_config
   SET config_value = '30'
 WHERE config_key = 'dialer.max_originate_ciclo'
   AND config_value = '6';
