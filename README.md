# support.lodge104.net

Infrastructure as code for the **Lodge 104 support desk**
([support.lodge104.net](https://support.lodge104.net), osTicket) on AWS,
managed with [Terragrunt](https://terragrunt.gruntwork.io/) and Terraform.

Each environment is a full, isolated stack: osTicket on an Auto Scaling group
of Amazon Linux 2023 (Graviton) LAMP instances, Aurora MySQL Serverless v2,
EFS, S3 for attachments, and a WAF-protected CloudFront distribution in front.
The repository follows the same layout and conventions as
[wp.lodge104.net](https://github.com/Lodge104/wp.lodge104.net) (thin shims,
`_common/` fragments, `_modules/`), with an ASG instead of EKS.

## Architecture

```mermaid
flowchart LR
    user([Agent / requester]) --> r53[Route 53]
    r53 --> cf[CloudFront + WAF]
    cf -->|HTTPS origin| alb[ALB<br/>CloudFront-only SG]
    subgraph vpc [VPC · no NAT]
        alb --> asg[osTicket ASG<br/>AL2023 arm64 · httpd + PHP-FPM]
        asg --> rds[(Aurora MySQL<br/>Serverless v2)]
        asg --> efs[(EFS<br/>locks · shared files)]
    end
    asg -. storage-s3 plugin .-> s3[(S3 attachments)]
    asg -. SMTP .-> ses[SES]
    asg -. IMAP OAuth2 .-> gmail[Google Workspace<br/>support@]
    asg -. logs + host metrics .-> cw[CloudWatch / Omni]

    subgraph global [global/]
        ib[Image Builder<br/>weekly AMI] --> ssm[/SSM /imagebuilder/.../]
    end
    gha[GitHub Actions<br/>ami-deploy] -- OIDC: apply + instance refresh --> asg
    ssm --> gha
```

- **Edge:** CloudFront terminates TLS (ACM). It applies the WAF (login rate limit, AWS managed rules for PHP/SQLi/bad inputs) and security headers. Static osTicket assets are cached; everything else passes through. A viewer-request function redirects `www.` and passes the viewer IP to the origin. The ALB only accepts CloudFront's origin-facing prefix list.
- **Compute:**
  - An ASG of Graviton instances in public subnets (there is no NAT gateway; the SG only allows HTTP from the ALB).
  - The AMI is fully baked: httpd, PHP-FPM, osTicket and plugins.
  - At boot, `osticket-bootstrap`:
    - mounts EFS (TLS + IAM) and reads Secrets Manager;
    - creates the DB user;
    - renders `ost-config.php` and applies pending schema upgrades;
    - starts the CloudWatch agent.
  - `api/cron.php` runs every minute from a systemd timer, under an EFS lock so only one instance runs it.
- **Data:**
  - Aurora MySQL Serverless v2 over TLS, with RDS-managed master credentials. Dev/test auto-pause.
  - Attachments in S3 via the storage-s3 plugin.
  - Sessions live in the database, so no sticky state is needed.
- **AMIs:** a weekly Image Builder pipeline (`global/ami-pipeline`) builds from the newest AL2023 image. It picks up **patch releases only**: the newest osTicket `1.18.x` and PHP `8.4.x` (streams pinned in `_common/shared/osticket.hcl`). Each new AMI is deployed blue/green by the `ami-deploy` GitHub Actions workflow (see below).
- **Observability:** the CloudWatch agent (`opentelemetry` config) sends httpd/PHP/bootstrap logs and host metrics; OTLP is enabled for Omni. Also: ALB/Aurora/EFS alarms with SNS, Aurora Database Insights, and WAF logs.

## Environments

| Env | Hostname | Notes |
|---|---|---|
| `prod` | `support.lodge104.net` (+ `www.`) | 2–4 × t4g.medium, Aurora writer + reader (0.5–8 ACU), deletion protection, 30-day backups, EFS backups. **Migrating from Lightsail:** see [docs/migration-lightsail.md](docs/migration-lightsail.md) |
| `test` | `test.support.lodge104.net` | 2–4 × t4g.small (exercises the same rollout as prod), Aurora 0–4 ACU, auto-pause. **Runs on weekends only** (see below) |
| `dev` | <http://localhost:8080> | **Local only**, on the Floci emulator: [dev/floci/README.md](dev/floci/README.md) |

All envs run in `us-east-1` (VPCs 10.30/10.31/10.32.0.0/16). DNS: prod owns
the hosted zone `support.lodge104.net`, delegated from `lodge104.net`
(`global/route53-delegation`, NS + DS for DNSSEC). `<env>.support.lodge104.net`
for dev and test is delegated from that prod zone
(`global/route53-env-delegation`).

Dev and test run the osTicket installer automatically on their empty
database (the admin password is in the `<name>-osticket` secret). Prod never
installs; it runs on the migrated Lightsail database.

### Test runs on weekends only

`schedule = "weekends"` in `test/env.hcl` tags the test ASG and alarms with
`Schedule`. The shared
[environment scheduler](https://docs.lodge104.net/infrastructure/lodge104-net/environment-scheduler)
runs test from Saturday 00:00 to Monday 00:00 Eastern; otherwise the ASG is at
0 and alarm actions are off.

- **Before a weekday `ami-deploy` run**, start test with a `ScheduleOverride`
  tag (see the wiki page). With test at 0, prod can receive an untested image.
- A weekday `app` apply in test starts the ASG until the next scheduler run
  (up to 30 minutes).

## AMI pipeline and deploy

```text
Sat 14:00 ET  Image Builder (global/ami-pipeline)
                newest AL2023 arm64 + dnf --releasever=latest
                + newest osTicket 1.18.x + PHP 8.4.x + pinned plugins
                → test phase → AMI + SSM /imagebuilder/net-lodge104-support/latest
              │ Sun 00:17 ET (.github/workflows/ami-deploy.yml, GitHub-hosted runner)
              ▼
           test: pin AMI → apply launch template → instance refresh (bake 1 h)
              ▼ approval in the `prod` GitHub environment
           prod: the same AMI (bake 15 min)
```

- **Pin:** `/net-lodge104-support/<env>/ami-id` (SSM) is the AMI an environment should run. Terraform builds the launch template from it, so state records each deploy.
- **Refresh:** `scripts/ami-deploy.sh` launches new instances before terminating old ones (min 100 % / max 200 % healthy), with the 5xx and unhealthy-host alarms and automatic rollback. If it fails, the pin and launch template go back to the running AMI.
- **Gate:** prod only gets the AMI after test ran it successfully and a reviewer approves.
- **Schema upgrades:** a new osTicket patch release may carry database patches. The first new instance applies them (`manage.php upgrade`, under an EFS lock) before it turns healthy.
- **Terraform never moves the ASG:** its launch template version is ignored after creation, so an `app` apply only creates a new template version. Run the `ami-deploy` workflow to roll it out.

### Authentication

No AWS keys are stored in GitHub. Each job gets a signed OIDC token that AWS exchanges for temporary credentials. The role (`_modules/github-oidc`) accepts it only from this repository, on `main`, in the matching GitHub environment, running `ami-deploy-env.yml`.

### Deploy setup (once)

1. If `global/ami-rollout` (the former rollout Lambda) is still deployed, destroy it **first**, from a checkout that still has it: `cd global/ami-rollout && terragrunt destroy`.
2. `terragrunt apply` in `global/github-oidc`, then in `test/us-east-1/app` and `prod/us-east-1/app` (creates the pins and tags the launch templates). A new pin takes the newest AMI, so for an environment that is **already running**, first record the image it runs: `aws ssm put-parameter --name /net-lodge104-support/<env>/ami-id --type String --value <running-ami>`, then `terragrunt import aws_ssm_parameter.ami_pin /net-lodge104-support/<env>/ami-id`.
Merge the workflow to `main` before using it: the roles trust only `main`, and schedules only run there.

3. `scripts/github-setup.sh <prod-reviewer>` creates the `test`/`prod` environments and protects `main`.
4. Add each role ARN from the `role_arns` output of `global/github-oidc` as the `AWS_ROLE_ARN` secret of its environment: `gh secret set AWS_ROLE_ARN --env test`.

Version streams and the plugin commit are set in
[`_common/shared/osticket.hcl`](_common/shared/osticket.hcl); moving to a new
minor (e.g. osTicket 1.19, PHP 8.5) is a deliberate change there.

## Repository layout

```text
root.hcl              Remote state (S3, one key per stack) + generated AWS provider
project.hcl           Project constants (name, domain, app label, parent zone)
_common/              ALL stack logic: one <stack>.hcl fragment per stack
  _env.hcl            Resolves env/region/project context for any stack
  shared/             Values other stacks need (osTicket streams, DB name, zone defaults)
  cloudfront/         CloudFront function source
  README.md           Detailed guide: "to change X, edit Y", env knobs, gotchas
_modules/             Local Terraform modules
  image-pipeline/     Image Builder pipeline; files/ = everything baked into the AMI
  github-oidc/        GitHub OIDC provider + AMI deploy roles
  osticket-asg/       Launch template, ASG, instance role, app secret
  monitoring/         Alarms + SNS
  osticket-attachments/, cloudfront-waf/, response-headers-policy/, ses-smtp-user/
dev/ test/ prod/
  env.hcl             Env-level knobs (sizing, flags) – only what differs
  us-east-1/
    region.hcl
    <stack>/terragrunt.hcl   10-line shim: include root + include _common/<stack>.hcl
global/<stack>/terragrunt.hcl  Account-wide stacks (zones, delegation, cutover, AMI pipeline, GitHub OIDC)
docs/                 Runbooks (Lightsail migration)
scripts/              Scaffolding, linting and no-op verification helpers
```

Every `terragrunt.hcl` under `dev/`, `test/`, `prod/` and `global/` is a
**thin shim**:

```hcl
include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "common" {
  path = "${get_repo_root()}/_common/vpc.hcl"
}

inputs = {}
```

So a routine change is one edit in `_common/` (applies to every env) or in an
env's `env.hcl` (one env only). See **[`_common/README.md`](_common/README.md)**
for where each setting lives and the full list of env knobs.

## Getting started

### Prerequisites

The [dev container](.devcontainer/devcontainer.json) (GitHub Codespaces or VS
Code) has everything installed. To work locally you need:

- Terragrunt **v1.2.x** (CI pins 1.2.4) and Terraform **≥ 1.9**
- AWS CLI v2 with the Session Manager plugin, with credentials for the
  project account (AWS IAM Identity Center / SSO)
- Optional: [`pre-commit`](https://pre-commit.com/) and `jq`

### First deployment (order)

```bash
# 0. State bucket (once): net-lodge104-support-terraform-state, versioned, SSE,
#    Block Public Access -- Terragrunt offers to create it on first run.
cd global/ami-pipeline && terragrunt apply      # 1. AMI pipeline
aws imagebuilder start-image-pipeline-execution \
  --image-pipeline-arn "$(terragrunt output -raw pipeline_arn)"   # 2. first AMI (~30 min)
cd ../github-oidc && terragrunt apply           # 3. deploy roles, then "Deploy setup" above
cd ../route53-prod && terragrunt apply         # 4. prod zone support.lodge104.net
cd ../route53-test && terragrunt apply         # 5. test zone
cd ../route53-env-delegation && terragrunt apply   # 6. NS + DS in the prod zone
cd ../route53-delegation && terragrunt apply   # 7. NS + DS in lodge104.net
cd ../../test && terragrunt run --all apply    # 8. env stacks
```

`terragrunt run --all` in an env also applies `global/route53-<env>` and
`global/ami-pipeline` as dependencies. ACM validation waits until the
delegations exist, so apply them first (steps 4–7). Step 7 makes the prod zone
authoritative for everything at and below `support.lodge104.net`; records for
those names left in `lodge104.net` stop resolving.

### Plan and apply a stack

```bash
aws sso login
cd test/us-east-1/app
terragrunt plan
terragrunt apply
```

State lives in `s3://net-lodge104-support-terraform-state/<stack path>/terraform.tfstate`
with S3-native locking. For read-only checks use `terragrunt plan -lock=false`.

> **Promote changes `dev → test → prod`** (dev is local: `dev/floci/floci.sh up`). A change in `_common/` affects
> every environment at once; plan it in each env before applying to prod.

### Connect to an instance

There is no SSH; use Session Manager:

```bash
id=$(aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names net-lodge104-support-<env>-osticket \
  --query 'AutoScalingGroups[0].Instances[0].InstanceId' --output text)
aws ssm start-session --target "$id"
sudo journalctl -u osticket-bootstrap      # boot log (also in CloudWatch)
```

## Common tasks

| Task | How |
|---|---|
| Resize an environment (instances, DB ACUs) | Edit `<env>/env.hcl` |
| Change a setting for all environments | Edit `_common/<stack>.hcl` |
| Bump a module version | `terraform { source }` in `_common/<stack>.hcl` |
| Change what is baked into the AMI | Edit `_modules/image-pipeline/files/*` or `_common/shared/osticket.hcl`, apply `global/ami-pipeline`, then start a pipeline run (or wait for Saturday) |
| Build an AMI now | `aws imagebuilder start-image-pipeline-execution --image-pipeline-arn <arn>` |
| Roll back to a previous AMI | Run the `ami-deploy` workflow with `ami_id` set; it goes through test, then prod (the AMI lifecycle keeps 6 images). During a refresh: `aws autoscaling rollback-instance-refresh` |
| Roll out a launch template change from `app` | Apply `app`, then run the `ami-deploy` workflow |
| Deploy by hand (workflow unavailable) | `scripts/ami-deploy.sh <env> <ami-id>` with administrator credentials |
| Get the test admin password (dev: see [dev/floci](dev/floci/README.md)) | `aws secretsmanager get-secret-value --secret-id net-lodge104-support-<env>-osticket` |
| Add a new stack | `scripts/new-stack.sh <stack> <module-source> [dev test prod \| global]` |
| Prove a refactor is a no-op | `scripts/render-snapshot.sh /tmp/before` → change → `scripts/render-snapshot.sh /tmp/after` → `diff -r` |

## Quality checks

| Check | Command | Runs in |
|---|---|---|
| HCL formatting | `terragrunt hcl fmt --check` | CI, pre-commit |
| Thin-shim lint | `scripts/lint-shims.sh` | CI, pre-commit |
| Offline render of all stacks | `scripts/render-snapshot.sh <dir>` | CI |
| Local modules | `terraform init -backend=false && terraform validate` | CI |
| AMI scripts | `bash -n`, `php -l` (AL2023 container) | CI, pre-commit (bash) |
| `_env.hcl` resolution | `scripts/verify-env-helper.sh` | manual |
| Terraform fmt / module docs | `terraform fmt`, `terraform-docs` | pre-commit |
| Security scan | tfsec | CI (`main`) |

```bash
pre-commit install          # run the checks on every commit
pre-commit run --all-files
```

## Further reading

- [`_common/README.md`](_common/README.md) – configuration guide, env knobs, Terragrunt gotchas
- [`docs/migration-lightsail.md`](docs/migration-lightsail.md) – moving the live Lightsail help desk to prod
- [`_modules/`](_modules) – module READMEs
- Wiki: [support.lodge104.net infrastructure](https://docs.lodge104.net/infrastructure/support-lodge104-net)

## License

Released into the public domain under [The Unlicense](LICENSE).
