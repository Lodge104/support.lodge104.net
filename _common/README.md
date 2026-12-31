# `_common/` – shared Terragrunt configuration

Every stack under `dev/`, `test/`, `prod/` and `global/` is a **thin shim**.
All logic lives here, so a routine change means editing **one file** in this
folder, and that change applies to every env at once.

```hcl
# <env>/<region>/<stack>/terragrunt.hcl  (or global/<stack>/terragrunt.hcl)
include "root" {
  path = find_in_parent_folders("root.hcl")     # remote state + provider
}

include "common" {
  path = "${get_repo_root()}/_common/<stack>.hcl" # source, deps, inputs
}

inputs = {}                                      # real one-off overrides only
```

## Layout

| Path | What it is |
|---|---|
| `../root.hcl` | Remote state (S3 key = stack path) and the generated `aws` provider. |
| `../project.hcl` | Project constants: `project_name`, `domain`, `app_label`. |
| `../<env>/env.hcl` | **Env-level knobs** (sizing, flags). Only values that differ from the `_common` defaults. |
| `../<env>/<region>/region.hcl` | `aws_region`, `cloudfront_origin_facing_prefix_list_id`. |
| `_env.hcl` | Helper that resolves the current stack's env/region/project context (see below). |
| `<stack>.hcl` | Full fragment for one stack: `terraform { source }`, `dependency` blocks with mocks, `locals`, `inputs`. |
| `route53-zone.hcl` | Shared by `global/route53-{dev,test,prod}`; the zone name comes from the folder name. |
| `shared/*.hcl` | Plain `locals` that **other** stacks need to read (see "Shared values"). |
| `cloudfront/www-redirect.js` | CloudFront viewer-request function: `www.` → apex 301, `X-Viewer-Ip` header. |

### Stacks and dependencies (per env)

```text
global/route53-<env> ─► acm ─► alb ─► cloudfront ◄─ cloudfront-waf, cloudfront-security-headers
vpc ─► alb, efs, rds                       │
alb, rds, efs ─► monitoring                ▼
vpc, alb, efs, rds, monitoring,       route53 (env apex → CloudFront, origin. → ALB)
  global/ami-pipeline ─► app
ses, attachments: standalone (credentials pasted into osTicket admin)
global: route53-delegation (◄ route53-prod), route53-env-delegation (◄ route53-{dev,test},
        route53-prod), ami-pipeline, github-oidc
```

`dev` runs on the Floci emulator. Its differences live entirely under `dev/`
(`dev/root.hcl` and a second `include "floci"` in a few shims, see
[`dev/floci/README.md`](../dev/floci/README.md)); don't add emulator
conditionals here.

## How to change X

| I want to… | Edit |
|---|---|
| Change a value for **one env** (sizing, a flag) | `<env>/env.hcl` – see the knob list below. |
| Change a default / module input for **all envs** | `_common/<stack>.hcl` |
| Bump a module version | `terraform { source }` in `_common/<stack>.hcl` |
| Add/change a dependency or its mock outputs | `dependency` blocks in `_common/<stack>.hcl` |
| Move osTicket or PHP to a new minor (e.g. 1.19 / 8.5) | `osticket_minor` / `php_stream` in `_common/shared/osticket.hcl` – applies at the next AMI build |
| Bump the osTicket-plugins commit / add a plugin | `osticket_plugins_ref`, `plugin_dirs`, `plugin_phars` in `_common/shared/osticket.hcl` |
| Change packages, vhost, PHP settings, boot logic, cron | `_modules/image-pipeline/files/*` (new AMI) |
| Change the AMI build schedule / retention | `_common/ami-pipeline.hcl` |
| Change deploy order or bake time | `.github/workflows/ami-deploy.yml` |
| Change which alarms gate a rollout | `_modules/monitoring` (`rollout_alarm_names` output) |
| Change the DB name / master user | `_common/shared/rds.hcl` |
| Change Aurora parameters | `cluster_parameter_group` in `_common/rds.hcl` |
| Change the CloudFront cache behaviours | `_common/cloudfront.hcl` (`locals.static_paths`) |
| Change WAF rules / rate-limited paths | `_modules/cloudfront-waf` (`login_paths`) and `_common/cloudfront-waf.hcl` |
| Change remote state / the provider block | `../root.hcl` |
| Add a one-off override for a single stack | `inputs = { … }` in that stack's shim (shallow-merged over the fragment's inputs) |
| Add a new stack | `scripts/new-stack.sh <stack> <module-source> [env …]` |

## Env-level knobs (`<env>/env.hcl`)

Required in every env: `env`, `vpc_cidr`, `rds_instances`, `rds_scaling`,
and an `app = { … }` map with `instance_types`, `min_size`, `max_size` and
`desired_capacity`.

Optional (default in brackets):

| Knob | Used by | Default |
|---|---|---|
| `is_prod` | everything via `_env.hcl` | `env == "prod"` |
| `rds_deletion_protection` | rds | `is_prod` |
| `rds_final_snapshot` | rds | `is_prod` |
| `rds_backup_retention_period` | rds | `30` in prod, `7` otherwise |
| `attachments_bucket` | attachments | `<name>-att` (max. 30 characters, the osTicket field limit) |
| `attachments_replica_region` | attachments – replica bucket `<bucket>-replica` in Deep Archive | none (prod: `us-west-1`) |
| `alarm_topic_name` | monitoring – existing SNS topic the alarms notify | the stack's own topic (test, prod: `lodge104-lambda`) |
| `alarm_email` | monitoring – email subscription to the stack's own topic | `null` |
| `cloudfront_origin_read_timeout` | cloudfront | `60` |
| `schedule` | app, monitoring – `Schedule` tag read by the shared [environment scheduler](https://docs.lodge104.net/infrastructure/lodge104-net/environment-scheduler) | none, always running (test: `weekends`) |

Values derived from `is_prod` without a knob: `allow_install` (app – dev/test
install on an empty DB, prod never), log retention (90 / 14 days), secret
recovery windows, EFS backups, bucket `force_destroy`.

Inside a fragment, read optional knobs with a default so `env.hcl` only lists
real differences:

```hcl
locals {
  ctx     = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
  timeout = try(local.ctx.env_vars.cloudfront_origin_read_timeout, 60)
}
```

## Shared values (`shared/`)

| File | Read by |
|---|---|
| `shared/osticket.hcl` | ami-pipeline (streams, plugins, web root, SSM parameter), app (SSM parameter, DB user, prefix, first-install values) |
| `shared/rds.hcl` | rds, app (`database_name`, `master_username`) |
| `shared/route53.hcl` | route53, route53-zone (defaults) |

## `_env.hcl` exports

`read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals` returns:

| Local | Example (dev) |
|---|---|
| `env` | `dev` (`global` for `global/` stacks) |
| `region` | `us-east-1` |
| `project` / `domain` | `net-lodge104-support` / `lodge104.net` |
| `name` | `net-lodge104-support-dev` – canonical resource-name prefix |
| `app_label` / `app_domain` | `support` / `support.lodge104.net` |
| `env_domain` | `dev.support.lodge104.net`; `support.lodge104.net` in prod (`null` in `global/`) |
| `is_prod` | flag, see knobs above |
| `env_vars`, `region_vars`, `project_vars` | raw `locals` of `env.hcl` / `region.hcl` / `project.hcl` |
| `stack_name`, `stack_path`, `is_global` | e.g. `vpc`, `dev/us-east-1/vpc`, `false` |
| `mock_outputs_allowed_terraform_commands` | `["init", "validate", "plan", "destroy"]` |

## Gotchas (Terragrunt v1.2.4)

- **Use `include` for fragments, `read_terragrunt_config` for helpers.** In a file loaded with `read_terragrunt_config()`, `find_in_parent_folders()` and `get_terragrunt_dir()` resolve from `_common/`, not from the stack. That's why `_env.hcl` walks up from `get_original_terragrunt_dir()`. `scripts/verify-env-helper.sh` checks this.
- **`include` is single-level.** A fragment can't `include` another file; read helpers with `read_terragrunt_config()` instead.
- **Fragments with `dependency` blocks can't be read from another stack.** `read_terragrunt_config()` tries to resolve the dependencies relative to the reader and fails. Put values other stacks need in `shared/<x>.hcl`.
- **`locals` are evaluated before dependencies.** Anything that uses `dependency.*.outputs` has to be written in `inputs`, not in `locals`.
- **Relative `config_path` resolves from the stack.** `config_path = "../vpc"` in a fragment points at the sibling stack of whichever env includes it.
- **SG rules live with the consumer.** The EFS and Aurora SGs have no ingress of their own. The app stack adds NFS/MySQL rules that reference the app SG, so efs/rds never depend on the app.
- **The ASG's template version is not Terraform's.** `_modules/osticket-asg` builds the launch template from the SSM AMI pin but ignores the ASG's template version, which `scripts/ami-deploy.sh` sets through gated refreshes. A `terragrunt apply` of `app` therefore never starts (or cancels) a refresh; run the `ami-deploy` workflow to roll out template changes.
- **AMI files are content-hashed.** Any edit under `_modules/image-pipeline/files/` (comments too) creates a new component and recipe version on the next `global/ami-pipeline` apply. It reaches instances at the next pipeline run.
- **Prod's SECRET_SALT comes from Lightsail.** The `app` secret value is ignored after creation; it is set by hand during the migration. Changing the salt later breaks every stored credential (the S3 plugin keys, email passwords).
- **`app` waits for the first AMI.** On a new account, the SSM parameter only exists after the first Image Builder run, so apply `global/ami-pipeline` and start a build before the env stacks.
- **Optional dependency outputs:** `scripts/render-snapshot.sh` uses `TG_EXPERIMENT=optional-dependency-outputs` and `render --no-dependency-outputs`, so rendering needs no AWS access.

## Checking a change is a no-op

```bash
scripts/render-snapshot.sh /tmp/before        # on the base branch
# ...make the change...
scripts/render-snapshot.sh /tmp/after
diff -r /tmp/before /tmp/after                 # empty diff == same config
scripts/lint-shims.sh                          # shims stay thin
terragrunt hcl fmt --check
```

`render-snapshot.sh` renders every stack offline (dependency outputs are not
fetched, so no AWS access is needed). Finish with a read-only
`terragrunt plan -lock=false` on the affected test/prod stacks.
