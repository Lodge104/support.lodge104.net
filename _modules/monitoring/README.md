# monitoring

CloudWatch alarms for one osTicket environment. They notify `alarm_topic_name` when set, otherwise the module's own SNS topic (CMK-encrypted, optional email subscription):

| Alarm | Gates rollout |
| ----- | :-----------: |
| `<name>-osticket-target-5xx`: target 5xx ≥ threshold/min (3 of 5) | ✔ |
| `<name>-osticket-unhealthy-hosts`: any unhealthy target (4 of 5 min) | ✔ |
| `<name>-osticket-no-healthy-hosts`: site down | |
| `<name>-osticket-latency-p95`: p95 response time | |
| `<name>-aurora-acu-high`: ACU utilisation > 90 % | |
| `<name>-aurora-connections-high` | |
| `<name>-efs-no-clients`: nothing has EFS mounted | |

`rollout_alarm_names` is passed to `osticket-asg`. An instance refresh that trips one of those alarms fails and rolls back.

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
| [aws_cloudwatch_metric_alarm.db_acu](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.db_connections](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.efs_client_connections](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.latency](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.no_healthy_hosts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.target_5xx](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.unhealthy_hosts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_kms_alias.alarms](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_alias) | resource |
| [aws_kms_key.alarms](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_key) | resource |
| [aws_sns_topic.alarms](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic) | resource |
| [aws_sns_topic_subscription.email](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic_subscription) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.key](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_alarm_email"></a> [alarm\_email](#input\_alarm\_email) | Email subscribed to the alarm topic (null = none). | `string` | `null` | no |
| <a name="input_alarm_topic_name"></a> [alarm\_topic\_name](#input\_alarm\_topic\_name) | Existing unencrypted SNS topic the alarms notify (null = this module's topic). | `string` | `null` | no |
| <a name="input_alb_arn_suffix"></a> [alb\_arn\_suffix](#input\_alb\_arn\_suffix) | n/a | `string` | n/a | yes |
| <a name="input_db_cluster_id"></a> [db\_cluster\_id](#input\_db\_cluster\_id) | n/a | `string` | n/a | yes |
| <a name="input_db_connections_threshold"></a> [db\_connections\_threshold](#input\_db\_connections\_threshold) | n/a | `number` | `200` | no |
| <a name="input_efs_id"></a> [efs\_id](#input\_efs\_id) | n/a | `string` | n/a | yes |
| <a name="input_latency_p95_seconds"></a> [latency\_p95\_seconds](#input\_latency\_p95\_seconds) | n/a | `number` | `3` | no |
| <a name="input_name"></a> [name](#input\_name) | Resource name prefix, e.g. net-lodge104-support-dev. | `string` | n/a | yes |
| <a name="input_schedule"></a> [schedule](#input\_schedule) | Value of the Schedule tag (null = always running). | `string` | `null` | no |
| <a name="input_target_5xx_threshold"></a> [target\_5xx\_threshold](#input\_target\_5xx\_threshold) | Target 5xx responses per minute that count as breaching. | `number` | `5` | no |
| <a name="input_target_group_arn_suffix"></a> [target\_group\_arn\_suffix](#input\_target\_group\_arn\_suffix) | n/a | `string` | n/a | yes |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_alarm_topic_arn"></a> [alarm\_topic\_arn](#output\_alarm\_topic\_arn) | n/a |
| <a name="output_rollout_alarm_names"></a> [rollout\_alarm\_names](#output\_rollout\_alarm\_names) | Alarms that gate (and roll back) an ASG instance refresh. |
<!-- END OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
