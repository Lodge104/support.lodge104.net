# Runbook: migrate support.lodge104.net from Lightsail to AWS (prod)

The live help desk runs on Lightsail. This runbook moves it to the `prod`
environment of this repository with a short maintenance window (≈ 30–60 min)
and keeps Lightsail as a rollback target until the new stack has proven itself.

## Current state (Lightsail)

| Piece | Lightsail today | Target (prod) |
|---|---|---|
| App | Instance `lodge104-support` (Bitnami LAMP, Debian 11, PHP 8.1, `micro_2_0`, static IP 52.55.171.251). osTicket **v1.17.4** in `/opt/bitnami/apache/htdocs` | ASG `net-lodge104-support-prod-osticket`, AL2023, PHP 8.4, osTicket **1.18.x** |
| Database | Lightsail MySQL 8.0 `lodge104-db-prod` (private), schema `` `support.lodge104.net` ``, user `lodge104_support`, prefix `ost_`, ≈ 131 MB, utf8mb4_0900_ai_ci | Aurora MySQL 3 (8.0) Serverless v2, schema `osticket`, user `osticket`, prefix `ost_` |
| Attachments | storage-s3 plugin, bucket `lodge104-osticket-attachments` (≈ 318 objects, 109 MB), IAM user `lodge104-osticket-s3` (over-broad policy) | New bucket `net-lodge104-support-prod-att` with a scoped IAM user. Files are copied **after** the cutover (step 8); until then prod keeps using the old bucket and key |
| Plugins | `auth-oauth2`, `storage-s3` (2 instances), `audit` (phar) | Baked into the AMI (`_common/shared/osticket.hcl`) |
| Mail | Inbound: Gmail IMAP (OAuth2) for `support@lodge104.net`. Outbound: SES SMTP 587 | Unchanged (settings live in the DB). New SES SMTP user from `prod/us-east-1/ses` |
| Cron | root crontab, `api/cron.php` every minute | systemd timer, EFS-locked |
| CDN / DNS | Lightsail distribution `lodge104-support-cdn` (d20qjikzgqcdex.cloudfront.net) holds the CNAMEs `support.` and `www.support.`. Route 53 A-alias records in `lodge104.net` (DNSSEC) | Prod CloudFront + WAF; records in the prod zone `support.lodge104.net` |

> **Status (2026-12-28):** the migration is done and prod serves
> support.lodge104.net. The attachments are in the new bucket, and the old
> bucket `lodge104-osticket-attachments` and the Lightsail support instance,
> static IP and distribution are deleted, so rolling back to Lightsail
> (step 7) is no longer possible. Still open: the old database
> `lodge104-db-prod` (step 9) and the old IAM and SES SMTP users. The steps
> below are kept as a record.

## Key facts

- **SECRET_SALT must carry over.** osTicket encrypts stored credentials (plugin config, including the S3 secret key and the OAuth2 client secret, plus email account passwords) with `SECRET_SALT`. Prod's app secret gets the Lightsail value **before** the first prod instance boots.
- **Schema upgrade:** the Lightsail schema is from 1.17.x, so the first prod instance runs `php manage.php upgrade` (`auto_upgrade = true`) under an EFS lock.
- **Plugin paths must match.** osTicket records each plugin's `install_path` (`plugins/storage-s3`, `plugins/auth-oauth2`, `plugins/audit.phar`). Check the Lightsail values (step 2) against `plugin_dirs`/`plugin_phars` in `_common/shared/osticket.hcl` before building the AMI prod will use.
- **Helpdesk URL** stays `https://support.lodge104.net/`. Prod has no other hostname, so test it through a hosts entry (step 5) before publishing DNS.
- **No automatic rollout during the migration.** Disable the promotion rule while you work, so a test refresh can't start a prod refresh mid-migration:

  ```bash
  aws events disable-rule --name net-lodge104-support-global-refresh-succeeded
  # ... re-enable after step 6:
  aws events enable-rule --name net-lodge104-support-global-refresh-succeeded
  ```

## 0. Prerequisites (days before)

1. Deploy `dev` and `test` and let at least one AMI roll through them (README "First deployment"). This proves the AMI, the bootstrap and the rollout.
2. Free the CloudFront aliases. CloudFront rejects a `support.` or
   `www.support.` alias that another distribution holds (`CNAMEAlreadyExists`).
   Find the holder and remove both aliases from it:

   ```bash
   aws cloudfront list-distributions \
     --query "DistributionList.Items[?contains(to_string(Aliases.Items),'support.lodge104.net')].[Id,DomainName]"
   aws lightsail get-distributions --query 'distributions[].[name,alternativeDomainNames]'
   ```

3. Create the prod zone and delegate it. From this point the new zone answers
   for `support.lodge104.net`, and records for it left in `lodge104.net` are
   ignored, so copy over anything you still need first.

   ```bash
   cd global/route53-prod && terragrunt apply
   cd ../route53-env-delegation && terragrunt apply   # dev/test NS + DS
   cd ../route53-delegation && terragrunt apply       # NS + DS in lodge104.net
   ```

4. Deploy prod **except** `app` and `route53` (the public records):

   ```bash
   cd prod
   terragrunt run --all apply --queue-exclude-dir us-east-1/app \
     --queue-exclude-dir us-east-1/route53
   ```

5. **Leave the old attachments bucket alone.** `lodge104-osticket-attachments`
   is not managed by Terraform. The migrated database keeps pointing the
   storage-s3 plugin at it, with the old access key, until the files are copied
   (step 8).

6. Check the Lightsail DB for **other schemas** (decides step 9):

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
into the Aurora schema `osticket` unchanged. From a workstation with admin
credentials, upload it to a temporary prefix and create a short-lived download
link (the prod instance role has no S3 access):

```bash
B=net-lodge104-support-prod-att
aws s3 cp osticket.sql.gz s3://$B/_migration/osticket.sql.gz
aws s3 presign s3://$B/_migration/osticket.sql.gz --expires-in 3600
```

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
   curl -fsS -o /tmp/osticket.sql.gz '<presigned URL>'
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

## 5. Verify before publishing DNS

The public records don't exist yet. Point your own machine at the prod
distribution with a temporary hosts entry (remove the Lightsail one from step 1):

```bash
cd prod/us-east-1/cloudfront
dig +short "$(terragrunt output -raw cloudfront_distribution_domain_name)"
# add "<one of those IPs> support.lodge104.net" to /etc/hosts
```

- Staff login at `/scp/` with existing accounts.
- Open a ticket with an attachment: the download must work. That proves the S3 plugin config and the SECRET_SALT carried over.
- **Admin → Manage → Plugins → Attachments on S3:** leave the bucket and access key as they are. They change in step 8.
- **Admin → Emails:**
  - Outgoing SMTP: replace the credentials with the ones from `net-lodge104-support-prod-ses-credentials`.
  - Incoming (Gmail OAuth2): re-authorize if osTicket asks.
  - Send a test email both ways.
- **Admin → Dashboard → Information:** osTicket 1.18.x, no pending upgrade, no `setup/` warning.
- CloudWatch: `/net-lodge104-support-prod/osticket/*` logs arrive and the alarms are OK.

## 6. Cutover (DNS)

1. Remove the temporary hosts entry.
2. Apply `prod/us-east-1/route53`. It publishes the A/AAAA alias records for
   `support.` and `www.support.` in the prod zone.
3. Set **Helpdesk Status = Online** in the prod admin. Check https://support.lodge104.net/ and https://www.support.lodge104.net/ (301 to apex).
4. Re-enable the rollout promotion rule (see "Key facts").

## 7. Rollback (until step 9)

- **Before step 6:** prod has no public records. Restore the Lightsail crontab (`sudo crontab ~/crontab.bak`) and set Helpdesk Online.
- **To serve from Lightsail again:**
  1. Remove the two aliases from the prod distribution (`_common/cloudfront.hcl`) and apply prod `cloudfront`.
  2. Attach the domains and certificate to a Lightsail distribution.
  3. In the prod zone `support.lodge104.net`, UPSERT A-alias records for both names to that distribution (hosted zone `Z2FDTNDATAQYW2`) with `aws route53 change-resource-record-sets`.
  4. Restore the crontab.

  Tickets created on AWS in the meantime must be re-entered by hand, so keep the window short.

## 8. After cutover

- Delete the old SES SMTP user.
- Delete `s3://net-lodge104-support-prod-att/_migration/`.
- Apply `prod/us-east-1/attachments` **before** copying, so that the replica in us-west-1 exists and every copied file replicates to it.
- **Copy the attachments** (can happen later; object keys stay the same):

  ```bash
  aws s3 sync s3://lodge104-osticket-attachments s3://net-lodge104-support-prod-att
  ```

  Then, in **both** storage-s3 instances, set the bucket to
  `net-lodge104-support-prod-att` and the access key to the one in
  secret `net-lodge104-support-prod-storage-s3`. Run the `sync` once more to
  catch files uploaded in between, and check that an old and a new attachment
  both download.
- Only after that, delete the old IAM user `lodge104-osticket-s3`, and the old
  bucket once you no longer need it. **Deleting either earlier breaks every
  existing attachment.**
- Take a final instance snapshot (`aws lightsail create-instance-snapshot`), then stop the Lightsail instance.

## 9. Decommission (after ~2 weeks)

- Take a final snapshot of the Lightsail DB. Then delete it, **but only if step 0.6 found no other schemas**. Otherwise drop just `` `support.lodge104.net` ``.
- Delete the Lightsail instance, its static IP, the distribution `lodge104-support-cdn`, and any Lightsail-era ACM validation records that are no longer used.
