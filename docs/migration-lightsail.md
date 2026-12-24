# Runbook: migrate support.lodge104.net from Lightsail to AWS (prod)

The live help desk runs on Lightsail. This runbook moves it to the `prod`
environment of this repository with a short maintenance window (≈ 30–60 min)
and keeps Lightsail as a rollback target until the new stack has proven itself.

## Current state (Lightsail)

| Piece | Lightsail today | Target (prod) |
|---|---|---|
| App | Instance `lodge104-support` (Bitnami LAMP, Debian 11, PHP 8.1, `micro_2_0`, static IP 52.55.171.251). osTicket **v1.17.4** in `/opt/bitnami/apache/htdocs` | ASG `net-lodge104-support-prod-osticket`, AL2023, PHP 8.4, osTicket **1.18.x** |
| Database | Lightsail MySQL 8.0 `lodge104-db-prod` (private), schema `` `support.lodge104.net` ``, user `lodge104_support`, prefix `ost_`, ≈ 131 MB, utf8mb4_0900_ai_ci | Aurora MySQL 3 (8.0) Serverless v2, schema `osticket`, user `osticket`, prefix `ost_` |
| Attachments | storage-s3 plugin, bucket `lodge104-osticket-attachments` (≈ 318 objects, 109 MB), IAM user `lodge104-osticket-s3` (over-broad policy) | Same bucket, **imported** into `prod/us-east-1/attachments`; new scoped IAM user |
| Plugins | `auth-oauth2`, `storage-s3` (2 instances), `audit` (phar) | Baked into the AMI (`_common/shared/osticket.hcl`) |
| Mail | Inbound: Gmail IMAP (OAuth2) for `support@lodge104.net`. Outbound: SES SMTP 587 | Unchanged (settings live in the DB). New SES SMTP user from `prod/us-east-1/ses` |
| Cron | root crontab, `api/cron.php` every minute | systemd timer, EFS-locked |
| CDN / DNS | Lightsail distribution `lodge104-support-cdn` (d20qjikzgqcdex.cloudfront.net) holds the CNAMEs `support.` and `www.support.`. Route 53 A-alias records in `lodge104.net` (DNSSEC) | Prod CloudFront + WAF; `global/route53-prod-cutover` |

> **Status at the time of writing:** the Lightsail instance was **stopped**
> (console, 2026-12-24 16:20 UTC) and the Lightsail distribution is disabled,
> so support.lodge104.net is currently not serving. The database is still
> running. Step 1 starts the instance for the data copy.

## Key facts

- **SECRET_SALT must carry over.** osTicket encrypts stored credentials (plugin config, including the S3 secret key and the OAuth2 client secret, plus email account passwords) with `SECRET_SALT`. Prod's app secret gets the Lightsail value **before** the first prod instance boots.
- **Schema upgrade:** the Lightsail schema is from 1.17.x, so the first prod instance runs `php manage.php upgrade` (`auto_upgrade = true`) under an EFS lock.
- **Plugin paths must match.** osTicket records each plugin's `install_path` (`plugins/storage-s3`, `plugins/auth-oauth2`, `plugins/audit.phar`). Check the Lightsail values (step 2) against `plugin_dirs`/`plugin_phars` in `_common/shared/osticket.hcl` before building the AMI prod will use.
- **Helpdesk URL** stays `https://support.lodge104.net/`. While testing on `prod.support.lodge104.net`, links in emails point at the production name. That's expected.
- **No automatic rollout during the migration.** Disable the promotion rule while you work, so a test refresh can't start a prod refresh mid-migration:

  ```bash
  aws events disable-rule --name net-lodge104-support-global-refresh-succeeded
  # ... re-enable after step 6:
  aws events enable-rule --name net-lodge104-support-global-refresh-succeeded
  ```

## 0. Prerequisites (days before)

1. Deploy `dev` and `test` and let at least one AMI roll through them (README "First deployment"). This proves the AMI, the bootstrap and the rollout.
2. Deploy prod **except** `app` and `attachments`:

   ```bash
   cd prod
   terragrunt run --all apply \
     --queue-exclude-dir us-east-1/app --queue-exclude-dir us-east-1/attachments
   ```

   `prod/env.hcl` has `app_domain_certificate = true`, so the ACM cert already covers `support.` and `www.support.` (validated in the parent zone). It also has `serves_app_domain = false`: the Lightsail distribution still owns those CNAMEs, so CloudFront can't take them yet.

3. **Adopt the attachments bucket** (no data moves):

   ```bash
   cd prod/us-east-1/attachments
   B=lodge104-osticket-attachments
   terragrunt import aws_s3_bucket.this $B
   terragrunt import aws_s3_bucket_public_access_block.this $B
   terragrunt import aws_s3_bucket_ownership_controls.this $B
   terragrunt import aws_s3_bucket_versioning.this $B
   terragrunt import aws_s3_bucket_server_side_encryption_configuration.this $B
   terragrunt plan     # expect: PAB on, TLS-only policy, lifecycle, new IAM user + secret
   terragrunt apply
   ```

   Block Public Access goes from all-off to all-on. The bucket is already `BucketOwnerEnforced` (no ACLs), and the plugin serves files through signed URLs, so nothing reads them publicly.

4. Check the Lightsail DB for **other schemas** (decides step 9):

   ```sql
   SELECT schema_name FROM information_schema.schemata
   WHERE schema_name NOT IN ('mysql','sys','information_schema','performance_schema');
   ```

## 1. Start Lightsail and enter maintenance

```bash
aws lightsail start-instance --instance-name lodge104-support
aws lightsail get-instance-state --instance-name lodge104-support   # wait for "running"
```

Reach the osTicket admin through the static IP (temporary hosts entry
`52.55.171.251 support.lodge104.net`, since the distribution is disabled):
**Admin → Settings → System → Helpdesk Status = Offline**. Then stop cron
(and with it mail fetching) so nothing writes during the copy:

```bash
ssh bitnami@52.55.171.251
sudo crontab -l > ~/crontab.bak && sudo crontab -r
```

## 2. Collect what the new stack needs

On the Lightsail instance:

```bash
cd /opt/bitnami/apache/htdocs
sudo grep -E "SECRET_SALT|DBHOST|DBNAME|DBUSER|TABLE_PREFIX" include/ost-config.php
ls include/plugins/
```

```sql
-- mysql -h <lightsail-db-endpoint> -u lodge104_support -p
SELECT id, name, install_path, isactive FROM `support.lodge104.net`.ost_plugin;
SELECT `key`, value FROM `support.lodge104.net`.ost_config
 WHERE namespace = 'core' AND `key` IN ('helpdesk_url', 'schema_signature', 'default_storage_bk');
```

## 3. Dump the database

The Lightsail DB is private, so dump it from the Lightsail instance:

```bash
mysqldump -h <lightsail-db-endpoint> -u lodge104_support -p \
  --single-transaction --routines --triggers --no-tablespaces \
  --set-gtid-purged=OFF --default-character-set=utf8mb4 \
  'support.lodge104.net' | gzip > osticket.sql.gz
# --set-gtid-purged exists only in MySQL's mysqldump; drop it for MariaDB's.
```

Without `--databases` the dump has no `CREATE DATABASE`/`USE`, so it loads
into the Aurora schema `osticket` unchanged. Upload it to a temporary private
prefix, e.g. `s3://lodge104-osticket-attachments/_migration/osticket.sql.gz`.

## 4. First prod boot (no public traffic yet)

1. Apply `prod/us-east-1/app` with **no instances**: put a one-off override in the shim, `inputs = { min_size = 0, desired_capacity = 0 }`.
2. Set the salt in the app secret. It was created with an unused random salt (prod never installs):

   ```bash
   SID=net-lodge104-support-prod-osticket
   aws secretsmanager get-secret-value --secret-id $SID --query SecretString --output text |
     jq --arg s '<SECRET_SALT from ost-config.php>' '.secret_salt = $s' |
     aws secretsmanager put-secret-value --secret-id $SID --secret-string file:///dev/stdin
   ```

3. Keep the ASG from replacing the instance while you work on it, then scale to one instance:

   ```bash
   ASG=net-lodge104-support-prod-osticket
   aws autoscaling suspend-processes --auto-scaling-group-name $ASG \
     --scaling-processes ReplaceUnhealthy HealthCheck AZRebalance
   aws autoscaling set-desired-capacity --auto-scaling-group-name $ASG --desired-capacity 1
   ```

    `osticket-bootstrap` mounts EFS and creates the `osticket` DB user. Then it logs `no osTicket tables and allow_install=false`.
4. Load the dump on that instance:

   ```bash
   aws ssm start-session --target <instance-id>
   sudo -i
   cfg=/etc/osticket/instance.json
   aws s3 cp s3://lodge104-osticket-attachments/_migration/osticket.sql.gz /tmp/
   M=$(aws secretsmanager get-secret-value --secret-id "$(jq -r .db_master_secret_arn $cfg)" \
         --query SecretString --output text)
   zcat /tmp/osticket.sql.gz | mysql -h "$(jq -r .db_host $cfg)" \
     -u "$(jq -r .username <<<"$M")" -p"$(jq -r .password <<<"$M")" \
     --ssl-ca=/etc/pki/rds/global-bundle.pem osticket
   rm /tmp/osticket.sql.gz
   systemctl restart osticket-bootstrap   # renders config, runs the 1.17 -> 1.18 upgrade
   journalctl -u osticket-bootstrap -n 50 --no-pager
   systemctl restart php-fpm
   ```

5. Resume the processes (`aws autoscaling resume-processes --auto-scaling-group-name $ASG`), remove the shim override and apply `app` again. `min_size` goes back to 2 and the ASG adds the second instance.

## 5. Verify on prod.support.lodge104.net

- Staff login at `/scp/` with existing accounts.
- Open a ticket with an attachment: the download must work. That proves the S3 plugin config and the SECRET_SALT carried over.
- **Admin → Manage → Plugins → Attachments on S3:**
  - Replace the access key with the one from secret `net-lodge104-support-prod-storage-s3`.
  - Save, then upload a test attachment.
- **Admin → Emails:**
  - Outgoing SMTP: replace the credentials with the ones from `net-lodge104-support-prod-ses-credentials`.
  - Incoming (Gmail OAuth2): re-authorize if osTicket asks.
  - Send a test email both ways.
- **Admin → Dashboard → Information:** osTicket 1.18.x, no pending upgrade, no `setup/` warning.
- CloudWatch: `/net-lodge104-support-prod/osticket/*` logs arrive and the alarms are OK.

## 6. Cutover (DNS)

1. Detach the custom domains from the Lightsail distribution so CloudFront can claim the CNAMEs. In the console: **Networking → lodge104-support-cdn → Custom domains → Detach**. Or by CLI:

   ```bash
   aws lightsail detach-certificate-from-distribution --distribution-name lodge104-support-cdn
   ```

2. Set `serves_app_domain = true` in `prod/env.hcl` and apply `prod/us-east-1/cloudfront`. The distribution gains the `support.` and `www.support.` aliases.
3. Apply `global/route53-prod-cutover`. It takes over the two A/AAAA alias records in place (`allow_overwrite`), so there's no NXDOMAIN window.
4. Set **Helpdesk Status = Online** in the prod admin. Check https://support.lodge104.net/ and https://www.support.lodge104.net/ (301 to apex).
5. Re-enable the rollout promotion rule (see "Key facts").

## 7. Rollback (until step 9)

- **Before step 6:** nothing public changed. Restore the Lightsail crontab (`sudo crontab ~/crontab.bak`), set Helpdesk Online and re-enable the Lightsail distribution.
- **After step 6:**
  1. UPSERT the two parent-zone records back to the Lightsail CDN (alias `d20qjikzgqcdex.cloudfront.net`, hosted zone `Z2FDTNDATAQYW2`) with `aws route53 change-resource-record-sets`.
  2. Set `serves_app_domain = false` and re-apply prod `cloudfront`.
  3. Re-attach the Lightsail domains and certificate.
  4. Restore the crontab.

  Tickets created on AWS in the meantime must be re-entered by hand, so keep the window short.

## 8. After cutover

- Delete the old IAM user `lodge104-osticket-s3` (its keys are no longer configured anywhere) and the old SES SMTP user.
- Delete `s3://lodge104-osticket-attachments/_migration/`.
- Take a final instance snapshot (`aws lightsail create-instance-snapshot`), then stop the Lightsail instance.

## 9. Decommission (after ~2 weeks)

- Take a final snapshot of the Lightsail DB. Then delete it, **but only if step 0.4 found no other schemas**. Otherwise drop just `` `support.lodge104.net` ``.
- Delete the Lightsail instance, its static IP, the distribution `lodge104-support-cdn`, and any Lightsail-era ACM validation records that are no longer used.
