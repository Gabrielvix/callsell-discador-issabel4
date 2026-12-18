<?php
/* Helper mínimo: DSN call_center para tabulação (sem webphone / contact search). */

function agent_console_dsnCallCenter()
{
    global $arrConf;
    if (isset($arrConf['cadena_dsn']) && $arrConf['cadena_dsn'] !== '') {
        return $arrConf['cadena_dsn'];
    }
    $configPath = 'modules/agent_console/configs/default.conf.php';
    if (file_exists($configPath)) {
        $arrConfModule = array();
        require $configPath;
        if (isset($arrConfModule['cadena_dsn']) && $arrConfModule['cadena_dsn'] !== '') {
            return $arrConfModule['cadena_dsn'];
        }
    }
    return 'mysql://asterisk:asterisk@localhost/call_center';
}

function agent_console_obtenerDBCallCenter()
{
    require_once 'libs/paloSantoDB.class.php';
    return new paloDB(agent_console_dsnCallCenter());
}
