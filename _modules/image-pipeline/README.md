# image-pipeline

Weekly EC2 Image Builder pipeline for the osTicket AMI (AL2023 arm64).

- **Access logs:** the build artifacts bucket logs to its own `-ami-logs-` bucket, kept 90 days.
- **Base image:** `amazon-linux-2023-arm64/x.x.x` (Amazon-managed, newest release) plus `dnf upgrade --releasever=latest`.
- **Component** (`files/`, staged in a private S3 bucket, because the inline component document is capped at 16,000 characters):
  - `install-packages.sh`: httpd, `php<stream>-*`, efs-utils, CloudWatch agent, the MariaDB client and the RDS CA bundle.
  - `install-osticket.sh`: the newest `v<minor>.x` GitHub release, sha256-verified. The full release goes in `/opt/osticket/release` (used by the installer) and is rsynced into the web root without `setup/`.
  - `install-plugins.sh`: osTicket-plugins at a pinned commit, built with `make.php hydrate`. Installed as folders or phars.
  - Runtime: `osticket-bootstrap.{sh,service}` (EFS, secrets, DB user, first install, `ost-config.php`, schema upgrade, CloudWatch agent), `osticket-cron.{service,timer}` (EFS-locked `api/cron.php` every minute), the vhost, php.ini and `healthz.php`.
- **Validate/test phases:** PHP extensions and versions, no `setup/`, plugins present, `httpd -t`, and healthz returning 503 when unconfigured.
- **Versions:** component and recipe versions are derived from content hashes, so any file change yields a new immutable version.
- **Distribution:** the AMI plus the SSM parameter `/imagebuilder/...` (`aws:ec2:image`). Nothing touches launch templates: deploys are `scripts/ami-deploy.sh`.
- **Lifecycle:** keeps the newest `keep_images` AMIs (rollback targets) and never deletes an AMI launched in the last 30 days.
- **Notifications:** an SNS topic (CMK-encrypted) gets build status. EventBridge sends FAILED builds to `failure_topic_name` (the shared `lodge104-lambda` topic), or to the build topic when that is unset. Failed, cancelled and rolling-back instance refreshes go to the same place.
- **Service-linked role:** the module creates `AWSServiceRoleForImageBuilder`. If the account already has it, import it before applying: `terragrunt import aws_iam_service_linked_role.imagebuilder arn:aws:iam::<account-id>:role/aws-service-role/imagebuilder.amazonaws.com/AWSServiceRoleForImageBuilder`.
- **Network:** build and test instances run in the default VPC, which must have DNS support enabled.

Build logs are in CloudWatch: `/aws/imagebuilder/<pipeline-name>`.

<!-- BEGINNING OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.72 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | ~> 6.72 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_cloudwatch_event_rule.build_failed](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_rule) | resource |
| [aws_cloudwatch_event_rule.refresh_failed](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_rule) | resource |
| [aws_cloudwatch_event_target.build_failed](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_target) | resource |
| [aws_cloudwatch_event_target.refresh_failed](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_target) | resource |
| [aws_iam_instance_profile.build](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_instance_profile) | resource |
| [aws_iam_role.build](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.lifecycle](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.notify](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.build_artifacts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy.notify](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy_attachment.build](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.lifecycle](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_service_linked_role.imagebuilder](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_service_linked_role) | resource |
| [aws_imagebuilder_component.osticket](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/imagebuilder_component) | resource |
| [aws_imagebuilder_distribution_configuration.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/imagebuilder_distribution_configuration) | resource |
| [aws_imagebuilder_image_pipeline.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/imagebuilder_image_pipeline) | resource |
| [aws_imagebuilder_image_recipe.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/imagebuilder_image_recipe) | resource |
| [aws_imagebuilder_infrastructure_configuration.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/imagebuilder_infrastructure_configuration) | resource |
| [aws_imagebuilder_lifecycle_policy.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/imagebuilder_lifecycle_policy) | resource |
| [aws_kms_alias.builds](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_alias) | resource |
| [aws_kms_key.builds](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_key) | resource |
| [aws_s3_bucket.artifacts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket) | resource |
| [aws_s3_bucket.logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket) | resource |
| [aws_s3_bucket_lifecycle_configuration.artifacts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_lifecycle_configuration) | resource |
| [aws_s3_bucket_lifecycle_configuration.logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_lifecycle_configuration) | resource |
| [aws_s3_bucket_logging.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_logging) | resource |
| [aws_s3_bucket_ownership_controls.artifacts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_ownership_controls) | resource |
| [aws_s3_bucket_ownership_controls.logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_ownership_controls) | resource |
| [aws_s3_bucket_policy.artifacts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_policy) | resource |
| [aws_s3_bucket_policy.logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_policy) | resource |
| [aws_s3_bucket_public_access_block.artifacts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_public_access_block) | resource |
| [aws_s3_bucket_public_access_block.logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_public_access_block) | resource |
| [aws_s3_bucket_server_side_encryption_configuration.artifacts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_server_side_encryption_configuration) | resource |
| [aws_s3_bucket_server_side_encryption_configuration.logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_server_side_encryption_configuration) | resource |
| [aws_s3_bucket_versioning.artifacts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_versioning) | resource |
| [aws_s3_bucket_versioning.logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_versioning) | resource |
| [aws_s3_object.build_files](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_object) | resource |
| [aws_security_group.build](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_sns_topic.builds](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic) | resource |
| [aws_sns_topic_policy.builds](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic_policy) | resource |
| [aws_sns_topic_subscription.email](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic_subscription) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.artifacts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.build_artifacts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.build_assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.builds_key](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.builds_topic](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.lifecycle_assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.notify_assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |
| [aws_subnets.default](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/subnets) | data source |
| [aws_vpc.default](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/vpc) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_failure_topic_name"></a> [failure\_topic\_name](#input\_failure\_topic\_name) | Existing unencrypted SNS topic for failed builds (null = this module's build topic). | `string` | `null` | no |
| <a name="input_image_scanning_enabled"></a> [image\_scanning\_enabled](#input\_image\_scanning\_enabled) | Scan output images with Amazon Inspector (requires Inspector enabled for EC2 in the account). | `bool` | `false` | no |
| <a name="input_instance_types"></a> [instance\_types](#input\_instance\_types) | Build/test instance types (Graviton, matching the arm64 parent image). | `list(string)` | <pre>[<br/>  "t4g.small",<br/>  "t4g.medium"<br/>]</pre> | no |
| <a name="input_keep_images"></a> [keep\_images](#input\_keep\_images) | Number of newest AMIs to keep as rollback targets. | `number` | `6` | no |
| <a name="input_name"></a> [name](#input\_name) | Name for the pipeline, recipe, component and related resources. | `string` | n/a | yes |
| <a name="input_notification_emails"></a> [notification\_emails](#input\_notification\_emails) | Email addresses subscribed to build notifications. | `list(string)` | `[]` | no |
| <a name="input_osticket_minor"></a> [osticket\_minor](#input\_osticket\_minor) | osTicket minor stream; each build installs the newest patch release in it (e.g. 1.18 -> v1.18.x). | `string` | n/a | yes |
| <a name="input_osticket_plugins_ref"></a> [osticket\_plugins\_ref](#input\_osticket\_plugins\_ref) | Pinned commit of github.com/osTicket/osTicket-plugins. | `string` | n/a | yes |
| <a name="input_parent_image"></a> [parent\_image](#input\_parent\_image) | Base image. Amazon-managed ARN with the x.x.x wildcard so every build starts from the newest AL2023 release. | `string` | `"arn:aws:imagebuilder:us-east-1:aws:image/amazon-linux-2023-arm64/x.x.x"` | no |
| <a name="input_php_stream"></a> [php\_stream](#input\_php\_stream) | AL2023 PHP package stream, e.g. 8.4 (php8.4-*). | `string` | n/a | yes |
| <a name="input_plugin_dirs"></a> [plugin\_dirs](#input\_plugin\_dirs) | Plugins installed as hydrated folders under include/plugins/<name>. | `list(string)` | <pre>[<br/>  "storage-s3",<br/>  "auth-oauth2"<br/>]</pre> | no |
| <a name="input_plugin_phars"></a> [plugin\_phars](#input\_plugin\_phars) | Plugins installed as include/plugins/<name>.phar. | `list(string)` | <pre>[<br/>  "audit"<br/>]</pre> | no |
| <a name="input_root_volume_size"></a> [root\_volume\_size](#input\_root\_volume\_size) | Root EBS volume size (GiB) of the AMI. | `number` | `16` | no |
| <a name="input_schedule_expression"></a> [schedule\_expression](#input\_schedule\_expression) | Image Builder cron expression for the weekly build. | `string` | `"cron(0 6 ? * MON *)"` | no |
| <a name="input_schedule_timezone"></a> [schedule\_timezone](#input\_schedule\_timezone) | IANA timezone for schedule\_expression. | `string` | `"America/New_York"` | no |
| <a name="input_ssm_parameter_name"></a> [ssm\_parameter\_name](#input\_ssm\_parameter\_name) | SSM parameter updated with each new AMI ID. Must be under /imagebuilder/ (service-linked role permission scope). | `string` | n/a | yes |
| <a name="input_web_root"></a> [web\_root](#input\_web\_root) | osTicket document root on the instance. | `string` | n/a | yes |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_component_arn"></a> [component\_arn](#output\_component\_arn) | Current osTicket component ARN. |
| <a name="output_notifications_topic_arn"></a> [notifications\_topic\_arn](#output\_notifications\_topic\_arn) | SNS topic for build notifications. |
| <a name="output_pipeline_arn"></a> [pipeline\_arn](#output\_pipeline\_arn) | Image pipeline ARN. |
| <a name="output_recipe_arn"></a> [recipe\_arn](#output\_recipe\_arn) | Current image recipe ARN. |
| <a name="output_ssm_parameter_name"></a> [ssm\_parameter\_name](#output\_ssm\_parameter\_name) | SSM parameter that holds the newest AMI ID. |
<!-- END OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
