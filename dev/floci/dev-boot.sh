#!/bin/bash
# Stands in for systemd on the Floci "instance" (a plain container): run the
# unchanged osticket-bootstrap, then start what the units would start. Called
# by the user data (app.hcl).
exec >>/var/log/osticket-bootstrap.log 2>&1
set -euo pipefail

# Floci's RDS proxy presents a certificate from Floci's CA, not the RDS one.
curl -fsS --retry 5 -o /etc/pki/rds/global-bundle.pem "${AWS_ENDPOINT_URL}/_floci/ca.pem"

# No NFS locally: the stubs make /mnt/efs an ordinary directory.
PATH="/opt/floci-stubs:$PATH" /usr/local/sbin/osticket-bootstrap

install -d /run/php-fpm
php-fpm -D
httpd -k start

nohup sh -c 'while sleep 60; do runuser -u apache -- php /var/www/osticket/api/cron.php; done' \
  </dev/null >>/var/log/osticket-cron.log 2>&1 &
