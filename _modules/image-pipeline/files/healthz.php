<?php
// ALB health check. 200 when PHP-FPM serves requests, the shared EFS volume
// is mounted and the instance bootstrap rendered ost-config.php.
//
// Deliberately does NOT query Aurora: the health check runs every 15s per
// target and would keep a scaled-down Serverless v2 cluster busy; database
// errors surface through the ALB 5xx alarms instead.
header('Cache-Control: no-store');
header('Content-Type: text/plain');

$checks = [
    'efs'    => is_dir('/mnt/efs/locks'),
    'config' => is_readable(__DIR__ . '/include/ost-config.php'),
];

$ok = !in_array(false, $checks, true);
http_response_code($ok ? 200 : 503);
foreach ($checks as $name => $pass) {
    echo $name, '=', $pass ? 'ok' : 'fail', "\n";
}
