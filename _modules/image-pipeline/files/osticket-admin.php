<?php
// osTicket instance helper (baked into the AMI, run as root by
// osticket-bootstrap). Reads a JSON document from stdin.
//
//   php osticket-admin.php render-config <path>   write ost-config.php
//   php osticket-admin.php install                first install (empty DB)
//
// The config is rendered with var_export() so no value (passwords, salt)
// can break out of its PHP string literal.

if (PHP_SAPI !== 'cli') {
    exit(1);
}

$cmd = $argv[1] ?? '';
$in = json_decode(stream_get_contents(STDIN), true, 16, JSON_THROW_ON_ERROR);

function need(array $in, string $key): string
{
    if (!isset($in[$key]) || !is_string($in[$key]) || $in[$key] === '') {
        fwrite(STDERR, "missing input: $key\n");
        exit(2);
    }
    return $in[$key];
}

switch ($cmd) {
case 'render-config':
    $path = $argv[2] ?? '';
    $defines = [
        'OSTINSTALLED'    => true,
        'SECRET_SALT'     => need($in, 'secret_salt'),
        'ADMIN_EMAIL'     => need($in, 'admin_email'),
        'DBTYPE'          => 'mysql',
        'DBHOST'          => need($in, 'db_host'),
        'DBNAME'          => need($in, 'db_name'),
        'DBUSER'          => need($in, 'db_user'),
        'DBPASS'          => need($in, 'db_password'),
        'TABLE_PREFIX'    => need($in, 'table_prefix'),
        // TLS to Aurora; mysqlnd enables SSL as soon as a CA is set.
        'DBSSLCA'         => need($in, 'db_ssl_ca'),
        'DBSSLCERT'       => null,
        'DBSSLKEY'        => null,
        // Apache (mod_remoteip + X-Forwarded-Proto) already presents the
        // real client IP and HTTPS flag, so osTicket trusts no proxies.
        'TRUSTED_PROXIES' => '',
        'LOCAL_NETWORKS'  => '127.0.0.0/24',
        'SESSION_SESSID'  => 'OSTSESSID',
    ];

    $php = "<?php\n// Rendered at boot by osticket-bootstrap -- do not edit.\n"
        . "if (!strcasecmp(basename(\$_SERVER['SCRIPT_NAME']), basename(__FILE__)) || !defined('INCLUDE_DIR'))\n"
        . "    die('kwaheri rafiki!');\n";
    foreach ($defines as $name => $value) {
        $php .= sprintf("define(%s, %s);\n", var_export($name, true), var_export($value, true));
    }

    $tmp = $path . '.tmp';
    if (file_put_contents($tmp, $php) === false || !rename($tmp, $path)) {
        fwrite(STDERR, "cannot write $path\n");
        exit(1);
    }
    break;

case 'install':
    // Drives osTicket's own web installer class from the CLI against the
    // full release (which still has setup/). SECRET_SALT is defined first,
    // so anything the installer encrypts uses the salt from Secrets Manager
    // that every instance renders into ost-config.php.
    $release = need($in, 'release_dir');
    define('SECRET_SALT', need($in, 'secret_salt'));
    $_SERVER['REMOTE_ADDR'] = '127.0.0.1';
    $_SERVER['SCRIPT_NAME'] = '/setup/install.php';

    chdir("$release/setup");
    require 'setup.inc.php';
    require_once INC_DIR . 'class.installer.php';

    $config = tempnam(sys_get_temp_dir(), 'ost-config');
    copy(INCLUDE_DIR . 'ost-sampleconfig.php', $config);

    $password = need($in, 'admin_password');
    $vars = [
        'name'         => need($in, 'helpdesk_name'),
        'helpdesk_url' => need($in, 'helpdesk_url'),
        'email'        => need($in, 'system_email'),
        'lang_id'      => 'en_US',
        'timezone'     => need($in, 'timezone'),
        'fname'        => 'System',
        'lname'        => 'Administrator',
        'admin_email'  => need($in, 'admin_email'),
        'username'     => need($in, 'admin_username'),
        'passwd'       => $password,
        'passwd2'      => $password,
        'prefix'       => need($in, 'table_prefix'),
        'dbhost'       => need($in, 'db_host'),
        'dbname'       => need($in, 'db_name'),
        'dbuser'       => need($in, 'db_user'),
        'dbpass'       => need($in, 'db_password'),
    ];

    $installer = new Installer($config);
    $ok = $installer->install($vars);
    unlink($config);
    if (!$ok) {
        fwrite(STDERR, 'osTicket install failed: ' . json_encode($installer->getErrors()) . "\n");
        exit(1);
    }
    echo "osTicket installed\n";
    break;

default:
    fwrite(STDERR, "usage: osticket-admin.php render-config <path> | install\n");
    exit(2);
}
