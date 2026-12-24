# dev on Floci

`dev` runs on your machine against [Floci](https://github.com/floci-io/floci),
a local AWS emulator. It uses no AWS account or credentials. `test` and `prod`
are unaffected.

## Use

Needs Docker (the dev container has it), Terragrunt, Terraform, the AWS CLI and
`jq`.

```bash
dev/floci/floci.sh up        # start Floci, build the image, apply all dev stacks (~8 min)
dev/floci/floci.sh logs      # boot log of the instance
dev/floci/floci.sh apply     # after a Terragrunt change
dev/floci/floci.sh image     # after changing what is baked into the AMI ...
dev/floci/floci.sh replace   # ... then boot a fresh instance from it
dev/floci/floci.sh down      # remove everything, including the data
```

Open <http://localhost:8080/scp/> and sign in as `lodgeadmin`. The password:

```bash
AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test aws --endpoint-url http://localhost:4566 \
  --region us-east-1 secretsmanager get-secret-value \
  --secret-id net-lodge104-support-dev-osticket --query SecretString --output text | jq -r .admin_password
```

Floci keeps its state in memory: after it restarts, run `down` and then `up`.

## How it is wired

Everything Floci-specific is under `dev/`; `_common/` and `_modules/` are the
same code test and prod run.

| File | What it changes for dev |
|---|---|
| `../root.hcl` | Found before the repository's `root.hcl`: state, provider and dummy credentials point at Floci |
| `acm.hcl`, `route53.hcl`, `route53-zone.hcl` | The zone is `dev/us-east-1/route53-dev`, without DNSSEC |
| `alb.hcl` | Plain HTTP on port 80 (published as 8080), no CloudFront prefix list |
| `app.hcl` | No Image Builder dependency; script user data instead of cloud-config; instance type for the host |
| `Dockerfile` | The "AMI": the same install scripts as Image Builder. Keep its configure step in step with `_modules/image-pipeline/main.tf` |
| `dev-boot.sh` | Stands in for systemd: runs `osticket-bootstrap`, then PHP-FPM, httpd and cron |

A dev shim opts in with a second include, `include "floci"`.

## What dev does not test

- **AMI build and rollout:** Image Builder and the rollout Lambda are not run.
- **Edge:** CloudFront and WAF are created but no traffic goes through them; no TLS.
- **EFS:** `/mnt/efs` is a local folder, so dev runs one instance.
- **The OS:** a container without systemd or cloud-init, with the host's CPU architecture (x86_64 on most PCs, not arm64).
- **Mail and attachments:** nothing is delivered through SES, and the S3 plugin is not configured.

Check those in `test`.
