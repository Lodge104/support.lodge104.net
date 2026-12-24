# ami-rollout

Gated blue/green rollout of new osTicket AMIs (Python 3.13 Lambda, arm64, triggered by EventBridge):

```text
Image Builder image AVAILABLE ─► dev + test: new LT version (explicit ImageId)
                                  + StartInstanceRefresh
test refresh Succeeded ─────────► prod: same, with the image test runs
refresh Failed / Cancelled /
  Rollback Succeeded ───────────► re-pin the newest LT version to the image
                                  the group still runs
```

Each refresh uses MinHealthy 100 / MaxHealthy 200 (launch before terminate), `SkipMatching`, `BakeTime`, `AutoRollback` and an `AlarmSpecification` taken from the ASG `osticket:rollout-alarms` tag. "Succeeded" only fires after the bake time with the alarms OK, so prod only gets images that test has run healthily.

**Why a Lambda:** Image Builder distribution can update launch templates itself, but it updates every target at once with no ordering or health gate. Instance-refresh auto-rollback also needs an explicit ImageId in a launch template version (not `$Latest`/`$Default` or an `resolve:ssm:` image reference).

**Notifications** (SNS, CMK-encrypted): rollout started, skipped (a refresh already in progress), and failure/rollback events.

**Manual rollout:** invoke the function with `{"rollout": "<stage>"}` to refresh a stage with the image in `$Latest`, which rolls out Terraform launch-template changes. Add `"image_id": "ami-..."` to roll to a specific AMI (manual promotion or rollback).

**Stage isolation:** a failing stage (for example, when dev's gate alarm is in ALARM, StartInstanceRefresh rejects the call) is reported and doesn't stop the other initial stages. The invocation then fails, so it shows up in Lambda metrics.

New versions are built from `$Latest`, so they carry any template changes Terraform made since the last rollout. After a failed or rolled-back refresh, `$Latest` is re-pinned to the running image, so it never holds a rejected AMI.

<!-- BEGINNING OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_archive"></a> [archive](#requirement\_archive) | ~> 2.7 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.72 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_archive"></a> [archive](#provider\_archive) | ~> 2.7 |
| <a name="provider_aws"></a> [aws](#provider\_aws) | ~> 6.72 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_cloudwatch_event_rule.image_available](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_rule) | resource |
| [aws_cloudwatch_event_rule.refresh_problem](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_rule) | resource |
| [aws_cloudwatch_event_rule.refresh_reverted](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_rule) | resource |
| [aws_cloudwatch_event_rule.refresh_succeeded](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_rule) | resource |
| [aws_cloudwatch_event_target.lambda](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_target) | resource |
| [aws_cloudwatch_event_target.problem](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_target) | resource |
| [aws_cloudwatch_log_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_iam_role.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_kms_alias.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_alias) | resource |
| [aws_kms_key.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_key) | resource |
| [aws_lambda_function.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lambda_function) | resource |
| [aws_lambda_permission.events](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lambda_permission) | resource |
| [aws_sns_topic.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic) | resource |
| [aws_sns_topic_policy.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic_policy) | resource |
| [aws_sns_topic_subscription.email](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic_subscription) | resource |
| [archive_file.lambda](https://registry.terraform.io/providers/hashicorp/archive/latest/docs/data-sources/file) | data source |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.key](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.topic](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_bake_time_seconds"></a> [bake\_time\_seconds](#input\_bake\_time\_seconds) | Time the refreshed group must stay healthy (alarms OK) before a refresh succeeds and promotes. | `number` | `1800` | no |
| <a name="input_initial_stages"></a> [initial\_stages](#input\_initial\_stages) | Stages (osticket:rollout-stage tag) that receive a new AMI as soon as it is built. | `list(string)` | <pre>[<br/>  "dev",<br/>  "test"<br/>]</pre> | no |
| <a name="input_instance_warmup_seconds"></a> [instance\_warmup\_seconds](#input\_instance\_warmup\_seconds) | n/a | `number` | `120` | no |
| <a name="input_name"></a> [name](#input\_name) | Resource name prefix, e.g. net-lodge104-support-global. | `string` | n/a | yes |
| <a name="input_notification_emails"></a> [notification\_emails](#input\_notification\_emails) | n/a | `list(string)` | `[]` | no |
| <a name="input_pipeline_name"></a> [pipeline\_name](#input\_pipeline\_name) | Image Builder pipeline/recipe name whose AVAILABLE images start a rollout. | `string` | n/a | yes |
| <a name="input_project"></a> [project](#input\_project) | Project name; matches the osticket:project tag and the ASG names <project>-<env>-osticket. | `string` | n/a | yes |
| <a name="input_promotions"></a> [promotions](#input\_promotions) | Stage -> next stage. A successful refresh in the key stage promotes its image to the value stage. | `map(string)` | <pre>{<br/>  "test": "prod"<br/>}</pre> | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_function_name"></a> [function\_name](#output\_function\_name) | n/a |
| <a name="output_notifications_topic_arn"></a> [notifications\_topic\_arn](#output\_notifications\_topic\_arn) | n/a |
<!-- END OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
