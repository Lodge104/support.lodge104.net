#!/bin/bash
# osTicket instance bootstrap (baked into the AMI; runs once per boot via
# osticket-bootstrap.service, before httpd/php-fpm start).
#
# Input: /etc/osticket/instance.json, written by the launch template's user
# data (_modules/osticket-asg). Steps:
#   1. mount the shared EFS volume (TLS + IAM) at /mnt/efs
#   2. fetch secrets (app secret + RDS-managed master secret)
#   3. create/refresh the osTicket DB user (idempotent, master credentials)
#   4. first install on an empty database, if allowed (dev/test only)
#   5. render include/ost-config.php
#   6. apply pending osTicket database upgrades (patch releases), if enabled
#   7. configure and start the CloudWatch agent (Omni: logs + host metrics)
set -euo pipefail
umask 077

cfg=/etc/osticket/instance.json
web_root=__WEB_ROOT__
release_dir=/opt/osticket/release
admin_php=/opt/osticket/bin/osticket-admin.php

j() { jq -er "$1" "$cfg"; }
log() { echo "osticket-bootstrap: $*"; }

region="$(j .region)"
export AWS_DEFAULT_REGION="$region"

# --- 1. EFS -------------------------------------------------------------------
efs_id="$(j .efs_id)"
install -d -m 0755 /mnt/efs
if ! mountpoint -q /mnt/efs; then
  grep -q "^${efs_id}:/ /mnt/efs " /etc/fstab ||
    echo "${efs_id}:/ /mnt/efs efs _netdev,noresvport,tls,iam 0 0" >>/etc/fstab
  for i in $(seq 1 30); do
    mount /mnt/efs && break
    log "EFS mount attempt $i failed; retrying"
    sleep 10
  done
  mountpoint -q /mnt/efs
fi
install -d -m 0775 -o apache -g apache /mnt/efs/locks /mnt/efs/attachments

# --- 2. Secrets ---------------------------------------------------------------
secret() { aws secretsmanager get-secret-value --secret-id "$1" --query SecretString --output text; }
app_secret="$(secret "$(j .app_secret_arn)")"
master_secret="$(secret "$(j .db_master_secret_arn)")"

db_host="$(j .db_host)"
db_name="$(j .db_name)"
db_user="$(j .db_user)"
db_password="$(jq -er .db_password <<<"$app_secret")"
table_prefix="$(j .table_prefix)"
ca=/etc/pki/rds/global-bundle.pem

mycnf="$(mktemp)"
trap 'rm -f "$mycnf"' EXIT
{
  echo "[client]"
  echo "host=${db_host}"
  echo "user=$(jq -er .username <<<"$master_secret")"
  printf 'password="%s"\n' "$(jq -er .password <<<"$master_secret" | sed 's/[\\"]/\\&/g')"
  echo "ssl-ca=${ca}"
  echo "ssl-verify-server-cert"
} >"$mycnf"
sql() { mysql --defaults-extra-file="$mycnf" --batch --skip-column-names "$@"; }

# --- 3. DB user ----------------------------------------------------------------
# Serverless v2 may be paused (min ACU 0); the first connection resumes it.
for i in $(seq 1 30); do
  err="$(sql -e 'SELECT 1' 2>&1 >/dev/null)" && break
  log "waiting for Aurora ($i): ${err}"
  sleep 10
done

q_pass="$(sed "s/'/''/g; s/\\\\/\\\\\\\\/g" <<<"$db_password")"
sql <<SQL
CREATE DATABASE IF NOT EXISTS \`${db_name}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
CREATE USER IF NOT EXISTS '${db_user}'@'%' IDENTIFIED BY '${q_pass}';
ALTER USER '${db_user}'@'%' IDENTIFIED BY '${q_pass}';
GRANT ALL PRIVILEGES ON \`${db_name}\`.* TO '${db_user}'@'%';
SQL

# --- 4. First install (empty database only) ----------------------------------
installed() {
  [[ "$(sql -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${db_name}' AND table_name='${table_prefix}config'")" != 0 ]]
}

secret_salt="$(jq -er .secret_salt <<<"$app_secret")"

if ! installed; then
  if [[ "$(j .allow_install)" == "true" ]]; then
    (
      # One instance installs; others wait, then see the tables.
      flock -w 600 9
      if ! installed; then
        log "empty database: running the osTicket installer"
        jq -n \
          --arg release_dir "$release_dir" \
          --arg secret_salt "$secret_salt" \
          --arg helpdesk_name "$(j .helpdesk_name)" \
          --arg helpdesk_url "$(j .helpdesk_url)" \
          --arg system_email "$(j .system_email)" \
          --arg admin_email "$(j .admin_email)" \
          --arg admin_username "$(j .admin_username)" \
          --arg admin_password "$(jq -er .admin_password <<<"$app_secret")" \
          --arg timezone "$(j .timezone)" \
          --arg table_prefix "$table_prefix" \
          --arg db_host "$db_host" --arg db_name "$db_name" \
          --arg db_user "$db_user" --arg db_password "$db_password" \
          '$ARGS.named' | php "$admin_php" install
      fi
    ) 9>/mnt/efs/locks/install.lock
  else
    log "database ${db_name} has no osTicket tables and allow_install=false (import the data first)"
  fi
fi

# --- 5. ost-config.php ---------------------------------------------------------
jq -n \
  --arg secret_salt "$secret_salt" \
  --arg admin_email "$(j .admin_email)" \
  --arg db_host "$db_host" --arg db_name "$db_name" \
  --arg db_user "$db_user" --arg db_password "$db_password" \
  --arg table_prefix "$table_prefix" \
  --arg db_ssl_ca "$ca" \
  '$ARGS.named' | php "$admin_php" render-config "$web_root/include/ost-config.php"
chown root:apache "$web_root/include/ost-config.php"
chmod 0640 "$web_root/include/ost-config.php"

# --- 6. Database upgrade --------------------------------------------------------
# A new AMI can carry a newer osTicket patch release whose schema patches the
# database still needs (and the Lightsail 1.17 -> 1.18 migration needs one
# run). One instance upgrades under the EFS lock; the rest find nothing to do.
if installed && [[ "$(j .auto_upgrade)" == "true" ]]; then
  (
    flock -w 900 9
    out="$(cd "$web_root" && runuser -u apache -- php manage.php upgrade 2>&1)" || {
      grep -q 'No upgrade is pending' <<<"$out" || {
        echo "$out" >&2
        exit 1
      }
    }
    log "upgrade: $(tail -n 1 <<<"$out")"
  ) 9>/mnt/efs/locks/upgrade.lock
fi

# --- 7. CloudWatch agent (Omni) ----------------------------------------------
cw=/opt/aws/amazon-cloudwatch-agent/etc/osticket.json
sed -e "s|__ENV__|$(j .env)|g" -e "s|__LOG_PREFIX__|$(j .log_group_prefix)|g" \
  /opt/osticket/cloudwatch-agent.json >"$cw"
chmod 0644 "$cw"
/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a fetch-config -m ec2 -c "file:${cw}" -s

log "done"
