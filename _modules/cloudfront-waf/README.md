# cloudfront-waf

CloudFront-scoped WAFv2 web ACL for osTicket:

- `LoginRateLimit`: blocks an IP that sends more than `login_rate_limit` POSTs per 5 minutes to any of `login_paths` (client and staff login, password reset, account registration).
- AWS managed rule groups: IP reputation, Common (body-size rules set to count, since attachments are large), Known bad inputs, PHP and SQL injection.
- WAF logging to CloudWatch Logs (`aws-waf-logs-*`).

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
| [aws_cloudwatch_log_group.waf](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_cloudwatch_log_resource_policy.waf](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_resource_policy) | resource |
| [aws_wafv2_web_acl.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/wafv2_web_acl) | resource |
| [aws_wafv2_web_acl_logging_configuration.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/wafv2_web_acl_logging_configuration) | resource |
| [aws_iam_policy_document.waf_logging](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_log_retention_days"></a> [log\_retention\_days](#input\_log\_retention\_days) | Retention period, in days, for the WAF CloudWatch Logs log group. | `number` | `30` | no |
| <a name="input_login_paths"></a> [login\_paths](#input\_login\_paths) | URI paths (exact match) whose POSTs count toward the login rate limit: osTicket client/staff login, password reset and self-registration. | `list(string)` | <pre>[<br/>  "/login.php",<br/>  "/scp/login.php",<br/>  "/pwreset.php",<br/>  "/scp/pwreset.php",<br/>  "/account.php"<br/>]</pre> | no |
| <a name="input_login_rate_limit"></a> [login\_rate\_limit](#input\_login\_rate\_limit) | Maximum login-style POST requests (var.login\_paths) allowed per client IP within login\_rate\_window\_seconds before that IP is blocked. Kept fairly high so many users behind one shared IP (e.g. a camp or event Wi-Fi) are not locked out. | `number` | `30` | no |
| <a name="input_login_rate_window_seconds"></a> [login\_rate\_window\_seconds](#input\_login\_rate\_window\_seconds) | Evaluation window, in seconds, for the login rate limit. AWS WAF allows 60, 120, 300 or 600. | `number` | `300` | no |
| <a name="input_name"></a> [name](#input\_name) | Name of the CloudFront WAF Web ACL. | `string` | n/a | yes |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_log_group_name"></a> [log\_group\_name](#output\_log\_group\_name) | Name of the CloudWatch Logs log group receiving WAF logs. |
| <a name="output_web_acl_arn"></a> [web\_acl\_arn](#output\_web\_acl\_arn) | ARN of the CloudFront-scoped WAF Web ACL. |
<!-- END OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
