# osticket-asg

osTicket web tier for one environment:

- **Launch template:** IMDSv2, encrypted gp3, public IP (no NAT). Its user data writes `/etc/osticket/instance.json`, which `osticket-bootstrap` reads at boot (no secrets in it).
- **ASG:**
  - Mixed instances (Graviton, on-demand), ELB health checks and CPU target tracking.
  - Launch-before-terminate (`instance_maintenance_policy` 100/200).
  - `instance_refresh` with auto-rollback, gated by the rollout alarms.
- **Secrets Manager secret:** `db_password`, `secret_salt`, `admin_password`. The value is ignored after creation, so the prod salt can be replaced with the Lightsail `SECRET_SALT`.
- **Instance role:** SSM, CloudWatch agent, the two secrets, and EFS `ClientMount`/`ClientWrite`.
- **Security groups:** app SG (HTTP from the ALB only), plus ingress rules on the EFS (2049) and Aurora (3306) SGs.
- **Log groups:** `/<name>/osticket/{httpd-access,httpd-error,php-fpm,bootstrap}`.

**AMI ownership:** the launch template takes its image from the `/<project>/<env>/ami-id` SSM pin (seeded with the newest build). The ASG's launch template version is ignored: `scripts/ami-deploy.sh` moves it through a gated instance refresh.

**EFS:** IAM-authorized mounts (`tls,iam`) squash root unless the role has `elasticfilesystem:ClientRootAccess`. The bootstrap runs as root and creates the shared directories, so the role includes it.

The ASG carries `osticket:project`, `osticket:rollout-stage` and `osticket:rollout-alarms` tags, which scope the deploy role and name the refresh gate alarms.

<!-- BEGINNING OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.72 |
| <a name="requirement_random"></a> [random](#requirement\_random) | ~> 3.7 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | ~> 6.72 |
| <a name="provider_random"></a> [random](#provider\_random) | ~> 3.7 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_autoscaling_group.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/autoscaling_group) | resource |
| [aws_autoscaling_policy.cpu](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/autoscaling_policy) | resource |
| [aws_cloudwatch_log_group.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_iam_instance_profile.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_instance_profile) | resource |
| [aws_iam_role.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy_attachment.managed](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_launch_template.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/launch_template) | resource |
| [aws_secretsmanager_secret.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret) | resource |
| [aws_secretsmanager_secret_version.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret_version) | resource |
| [aws_security_group.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_vpc_security_group_egress_rule.app_all](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_egress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.app_http](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.db](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.efs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [random_password.admin](https://registry.terraform.io/providers/hashicorp/random/latest/docs/resources/password) | resource |
| [random_password.db](https://registry.terraform.io/providers/hashicorp/random/latest/docs/resources/password) | resource |
| [random_password.salt](https://registry.terraform.io/providers/hashicorp/random/latest/docs/resources/password) | resource |
| [aws_iam_policy_document.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |
| [aws_ssm_parameter.ami](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/ssm_parameter) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_admin_email"></a> [admin\_email](#input\_admin\_email) | Admin email (first install; also ADMIN\_EMAIL in ost-config.php). | `string` | n/a | yes |
| <a name="input_admin_username"></a> [admin\_username](#input\_admin\_username) | Initial admin username (first install only). | `string` | `"lodgeadmin"` | no |
| <a name="input_alb_security_group_id"></a> [alb\_security\_group\_id](#input\_alb\_security\_group\_id) | n/a | `string` | n/a | yes |
| <a name="input_allow_install"></a> [allow\_install](#input\_allow\_install) | Run the osTicket installer when the database is empty (dev/test). Prod imports the Lightsail data instead. | `bool` | `false` | no |
| <a name="input_ami_ssm_parameter"></a> [ami\_ssm\_parameter](#input\_ami\_ssm\_parameter) | SSM parameter with the newest AMI ID (initial image only; later images arrive through the rollout). | `string` | n/a | yes |
| <a name="input_auto_upgrade"></a> [auto\_upgrade](#input\_auto\_upgrade) | Apply pending osTicket schema upgrades at boot. | `bool` | `true` | no |
| <a name="input_cpu_target"></a> [cpu\_target](#input\_cpu\_target) | Target average CPU % for target-tracking scaling. | `number` | `60` | no |
| <a name="input_db_host"></a> [db\_host](#input\_db\_host) | --- osTicket ------------------------------------------------------------------ | `string` | n/a | yes |
| <a name="input_db_master_secret_arn"></a> [db\_master\_secret\_arn](#input\_db\_master\_secret\_arn) | RDS-managed master user secret (used at boot to create/refresh the osTicket DB user). | `string` | n/a | yes |
| <a name="input_db_name"></a> [db\_name](#input\_db\_name) | n/a | `string` | n/a | yes |
| <a name="input_db_security_group_id"></a> [db\_security\_group\_id](#input\_db\_security\_group\_id) | n/a | `string` | n/a | yes |
| <a name="input_db_user"></a> [db\_user](#input\_db\_user) | n/a | `string` | `"osticket"` | no |
| <a name="input_desired_capacity"></a> [desired\_capacity](#input\_desired\_capacity) | n/a | `number` | n/a | yes |
| <a name="input_efs_arn"></a> [efs\_arn](#input\_efs\_arn) | n/a | `string` | n/a | yes |
| <a name="input_efs_id"></a> [efs\_id](#input\_efs\_id) | n/a | `string` | n/a | yes |
| <a name="input_efs_security_group_id"></a> [efs\_security\_group\_id](#input\_efs\_security\_group\_id) | n/a | `string` | n/a | yes |
| <a name="input_env"></a> [env](#input\_env) | Environment (dev/test/prod). Also the rollout stage tag. | `string` | n/a | yes |
| <a name="input_health_check_grace_period"></a> [health\_check\_grace\_period](#input\_health\_check\_grace\_period) | Seconds before ELB health counts (bootstrap may wait for a paused Aurora to resume). | `number` | `600` | no |
| <a name="input_helpdesk_name"></a> [helpdesk\_name](#input\_helpdesk\_name) | n/a | `string` | `"Lodge 104 Support"` | no |
| <a name="input_helpdesk_url"></a> [helpdesk\_url](#input\_helpdesk\_url) | n/a | `string` | n/a | yes |
| <a name="input_instance_types"></a> [instance\_types](#input\_instance\_types) | Graviton instance types, in priority order. | `list(string)` | n/a | yes |
| <a name="input_log_retention_in_days"></a> [log\_retention\_in\_days](#input\_log\_retention\_in\_days) | --- misc ---------------------------------------------------------------------- | `number` | `30` | no |
| <a name="input_max_size"></a> [max\_size](#input\_max\_size) | n/a | `number` | n/a | yes |
| <a name="input_min_size"></a> [min\_size](#input\_min\_size) | n/a | `number` | n/a | yes |
| <a name="input_name"></a> [name](#input\_name) | Resource name prefix, e.g. net-lodge104-support-dev. | `string` | n/a | yes |
| <a name="input_project"></a> [project](#input\_project) | Project name; tags the ASG for the AMI deploy. | `string` | n/a | yes |
| <a name="input_rollout_alarm_names"></a> [rollout\_alarm\_names](#input\_rollout\_alarm\_names) | CloudWatch alarms that fail and roll back an instance refresh. | `list(string)` | `[]` | no |
| <a name="input_root_volume_size"></a> [root\_volume\_size](#input\_root\_volume\_size) | n/a | `number` | `16` | no |
| <a name="input_secret_recovery_window_in_days"></a> [secret\_recovery\_window\_in\_days](#input\_secret\_recovery\_window\_in\_days) | n/a | `number` | `7` | no |
| <a name="input_subnet_ids"></a> [subnet\_ids](#input\_subnet\_ids) | Subnets for the instances (public subnets: there is no NAT gateway). | `list(string)` | n/a | yes |
| <a name="input_system_email"></a> [system\_email](#input\_system\_email) | Default system email (first install only). | `string` | n/a | yes |
| <a name="input_table_prefix"></a> [table\_prefix](#input\_table\_prefix) | n/a | `string` | `"ost_"` | no |
| <a name="input_target_group_arn"></a> [target\_group\_arn](#input\_target\_group\_arn) | n/a | `string` | n/a | yes |
| <a name="input_timezone"></a> [timezone](#input\_timezone) | n/a | `string` | `"America/Chicago"` | no |
| <a name="input_vpc_id"></a> [vpc\_id](#input\_vpc\_id) | --- network ------------------------------------------------------------------- | `string` | n/a | yes |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_app_secret_arn"></a> [app\_secret\_arn](#output\_app\_secret\_arn) | Secret with db\_password, secret\_salt and admin\_password. |
| <a name="output_autoscaling_group_arn"></a> [autoscaling\_group\_arn](#output\_autoscaling\_group\_arn) | n/a |
| <a name="output_autoscaling_group_name"></a> [autoscaling\_group\_name](#output\_autoscaling\_group\_name) | n/a |
| <a name="output_instance_role_arn"></a> [instance\_role\_arn](#output\_instance\_role\_arn) | n/a |
| <a name="output_launch_template_id"></a> [launch\_template\_id](#output\_launch\_template\_id) | n/a |
| <a name="output_log_group_prefix"></a> [log\_group\_prefix](#output\_log\_group\_prefix) | n/a |
| <a name="output_security_group_id"></a> [security\_group\_id](#output\_security\_group\_id) | n/a |
<!-- END OF PRE-COMMIT-TERRAFORM DOCS HOOK -->

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.72 |
| <a name="requirement_random"></a> [random](#requirement\_random) | ~> 3.7 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | 6.75.0 |
| <a name="provider_random"></a> [random](#provider\_random) | 3.9.1 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_autoscaling_group.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/autoscaling_group) | resource |
| [aws_autoscaling_policy.cpu](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/autoscaling_policy) | resource |
| [aws_cloudwatch_log_group.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_iam_instance_profile.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_instance_profile) | resource |
| [aws_iam_role.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy_attachment.managed](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_launch_template.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/launch_template) | resource |
| [aws_secretsmanager_secret.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret) | resource |
| [aws_secretsmanager_secret_version.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret_version) | resource |
| [aws_security_group.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_ssm_parameter.ami_pin](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ssm_parameter) | resource |
| [aws_vpc_security_group_egress_rule.app_all](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_egress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.app_http](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.db](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.efs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [random_password.admin](https://registry.terraform.io/providers/hashicorp/random/latest/docs/resources/password) | resource |
| [random_password.db](https://registry.terraform.io/providers/hashicorp/random/latest/docs/resources/password) | resource |
| [random_password.salt](https://registry.terraform.io/providers/hashicorp/random/latest/docs/resources/password) | resource |
| [aws_iam_policy_document.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |
| [aws_ssm_parameter.ami](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/ssm_parameter) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_admin_email"></a> [admin\_email](#input\_admin\_email) | Admin email (first install; also ADMIN\_EMAIL in ost-config.php). | `string` | n/a | yes |
| <a name="input_admin_username"></a> [admin\_username](#input\_admin\_username) | Initial admin username (first install only). | `string` | `"lodgeadmin"` | no |
| <a name="input_alb_security_group_id"></a> [alb\_security\_group\_id](#input\_alb\_security\_group\_id) | n/a | `string` | n/a | yes |
| <a name="input_allow_install"></a> [allow\_install](#input\_allow\_install) | Run the osTicket installer when the database is empty (dev/test). Prod imports the Lightsail data instead. | `bool` | `false` | no |
| <a name="input_ami_ssm_parameter"></a> [ami\_ssm\_parameter](#input\_ami\_ssm\_parameter) | SSM parameter with the newest AMI ID. Only seeds the environment's AMI pin on creation. | `string` | n/a | yes |
| <a name="input_auto_upgrade"></a> [auto\_upgrade](#input\_auto\_upgrade) | Apply pending osTicket schema upgrades at boot. | `bool` | `true` | no |
| <a name="input_cpu_target"></a> [cpu\_target](#input\_cpu\_target) | Target average CPU % for target-tracking scaling. | `number` | `60` | no |
| <a name="input_db_host"></a> [db\_host](#input\_db\_host) | --- osTicket ------------------------------------------------------------------ | `string` | n/a | yes |
| <a name="input_db_master_secret_arn"></a> [db\_master\_secret\_arn](#input\_db\_master\_secret\_arn) | RDS-managed master user secret (used at boot to create/refresh the osTicket DB user). | `string` | n/a | yes |
| <a name="input_db_name"></a> [db\_name](#input\_db\_name) | n/a | `string` | n/a | yes |
| <a name="input_db_security_group_id"></a> [db\_security\_group\_id](#input\_db\_security\_group\_id) | n/a | `string` | n/a | yes |
| <a name="input_db_user"></a> [db\_user](#input\_db\_user) | n/a | `string` | `"osticket"` | no |
| <a name="input_desired_capacity"></a> [desired\_capacity](#input\_desired\_capacity) | n/a | `number` | n/a | yes |
| <a name="input_efs_arn"></a> [efs\_arn](#input\_efs\_arn) | n/a | `string` | n/a | yes |
| <a name="input_efs_id"></a> [efs\_id](#input\_efs\_id) | n/a | `string` | n/a | yes |
| <a name="input_efs_security_group_id"></a> [efs\_security\_group\_id](#input\_efs\_security\_group\_id) | n/a | `string` | n/a | yes |
| <a name="input_env"></a> [env](#input\_env) | Environment (dev/test/prod). Also the rollout stage tag. | `string` | n/a | yes |
| <a name="input_health_check_grace_period"></a> [health\_check\_grace\_period](#input\_health\_check\_grace\_period) | Seconds before ELB health counts (bootstrap may wait for a paused Aurora to resume). | `number` | `600` | no |
| <a name="input_helpdesk_name"></a> [helpdesk\_name](#input\_helpdesk\_name) | n/a | `string` | `"Lodge 104 Support"` | no |
| <a name="input_helpdesk_url"></a> [helpdesk\_url](#input\_helpdesk\_url) | n/a | `string` | n/a | yes |
| <a name="input_instance_types"></a> [instance\_types](#input\_instance\_types) | Graviton instance types, in priority order. | `list(string)` | n/a | yes |
| <a name="input_log_retention_in_days"></a> [log\_retention\_in\_days](#input\_log\_retention\_in\_days) | --- misc ---------------------------------------------------------------------- | `number` | `30` | no |
| <a name="input_max_size"></a> [max\_size](#input\_max\_size) | n/a | `number` | n/a | yes |
| <a name="input_min_size"></a> [min\_size](#input\_min\_size) | n/a | `number` | n/a | yes |
| <a name="input_name"></a> [name](#input\_name) | Resource name prefix, e.g. net-lodge104-support-dev. | `string` | n/a | yes |
| <a name="input_project"></a> [project](#input\_project) | Project name; tags the ASG for the AMI deploy. | `string` | n/a | yes |
| <a name="input_rollout_alarm_names"></a> [rollout\_alarm\_names](#input\_rollout\_alarm\_names) | CloudWatch alarms that fail and roll back an instance refresh. | `list(string)` | `[]` | no |
| <a name="input_root_volume_size"></a> [root\_volume\_size](#input\_root\_volume\_size) | n/a | `number` | `16` | no |
| <a name="input_secret_recovery_window_in_days"></a> [secret\_recovery\_window\_in\_days](#input\_secret\_recovery\_window\_in\_days) | n/a | `number` | `7` | no |
| <a name="input_subnet_ids"></a> [subnet\_ids](#input\_subnet\_ids) | Subnets for the instances (public subnets: there is no NAT gateway). | `list(string)` | n/a | yes |
| <a name="input_system_email"></a> [system\_email](#input\_system\_email) | Default system email (first install only). | `string` | n/a | yes |
| <a name="input_table_prefix"></a> [table\_prefix](#input\_table\_prefix) | n/a | `string` | `"ost_"` | no |
| <a name="input_target_group_arn"></a> [target\_group\_arn](#input\_target\_group\_arn) | n/a | `string` | n/a | yes |
| <a name="input_timezone"></a> [timezone](#input\_timezone) | n/a | `string` | `"America/Chicago"` | no |
| <a name="input_vpc_id"></a> [vpc\_id](#input\_vpc\_id) | --- network ------------------------------------------------------------------- | `string` | n/a | yes |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_app_secret_arn"></a> [app\_secret\_arn](#output\_app\_secret\_arn) | Secret with db\_password, secret\_salt and admin\_password. |
| <a name="output_autoscaling_group_arn"></a> [autoscaling\_group\_arn](#output\_autoscaling\_group\_arn) | n/a |
| <a name="output_autoscaling_group_name"></a> [autoscaling\_group\_name](#output\_autoscaling\_group\_name) | n/a |
| <a name="output_instance_role_arn"></a> [instance\_role\_arn](#output\_instance\_role\_arn) | n/a |
| <a name="output_launch_template_id"></a> [launch\_template\_id](#output\_launch\_template\_id) | n/a |
| <a name="output_log_group_prefix"></a> [log\_group\_prefix](#output\_log\_group\_prefix) | n/a |
| <a name="output_security_group_id"></a> [security\_group\_id](#output\_security\_group\_id) | n/a |
<!-- END_TF_DOCS -->