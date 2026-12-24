#!/bin/bash
# Installs the LAMP runtime for osTicket on Amazon Linux 2023 (arm64).
#
# Patch-only by construction: AL2023 ships PHP as versioned package streams
# (php8.4-*), which only ever receive 8.4.x patch releases. `--releasever=latest`
# moves the build to the newest AL2023 repository snapshot so every weekly
# build picks up all security/bugfix updates published since the base image.
#
# Env: PHP_STREAM (e.g. 8.4)
set -euo pipefail

: "${PHP_STREAM:?}"
p="php${PHP_STREAM}"

dnf -y upgrade --releasever=latest
dnf -y --releasever=latest install \
  httpd \
  "${p}" "${p}-cli" "${p}-common" "${p}-fpm" \
  "${p}-gd" "${p}-intl" "${p}-mbstring" "${p}-mysqlnd" "${p}-opcache" \
  "${p}-xml" "${p}-zip" "${p}-sodium" "${p}-process" "${p}-bcmath" \
  "${p}-ldap" "${p}-soap" "${p}-pecl-apcu" \
  amazon-efs-utils amazon-cloudwatch-agent \
  mariadb1011 \
  jq unzip git rsync

# Never let a later `dnf upgrade` on a running instance move to another PHP
# stream: instances are immutable and only change through a new AMI.
rpm -q "${p}-cli" >/dev/null

# Amazon RDS CA bundle for TLS to Aurora (DBSSLCA in ost-config.php).
install -d -m 0755 /etc/pki/rds
curl -fsSL --retry 5 -o /etc/pki/rds/global-bundle.pem \
  https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem
test -s /etc/pki/rds/global-bundle.pem

# The osTicket vhost config defines its own access log format (client IP,
# latency, CloudFront request ID); drop the stock one so lines aren't doubled.
sed -i -E 's|^(\s*CustomLog "logs/access_log" combined)|#\1|' /etc/httpd/conf/httpd.conf
grep -qE '^\s*#\s*CustomLog "logs/access_log" combined' /etc/httpd/conf/httpd.conf

# Stock welcome page and test vhosts are not wanted.
rm -f /etc/httpd/conf.d/welcome.conf /etc/httpd/conf.d/userdir.conf /etc/httpd/conf.d/autoindex.conf

systemctl enable php-fpm httpd
