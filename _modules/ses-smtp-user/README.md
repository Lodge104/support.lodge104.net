# ses-smtp-user

IAM user plus SES SMTP credentials for osTicket's outgoing mail account. The SES domain identity (DKIM/SPF/DMARC) for the domain must already exist.

- `ses:SendRawEmail`/`ses:SendEmail` is limited to the domain identity, the configuration set and `from_addresses` (an `ses:FromAddress` condition).
- The SMTP username and password (derived from the access key, SigV4) are stored in Secrets Manager as `{username, password, host, port}`.
- osTicket keeps SMTP settings in its database: paste the values in **Admin → Emails → \<account\> → Outgoing (SMTP)**, host `email-smtp.<region>.amazonaws.com`, port 587 (STARTTLS).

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
| [aws_iam_access_key.smtp](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_access_key) | resource |
| [aws_iam_user.smtp](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_user) | resource |
| [aws_iam_user_policy.send_email](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_user_policy) | resource |
| [aws_secretsmanager_secret.smtp_credentials](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret) | resource |
| [aws_secretsmanager_secret_version.smtp_credentials](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret_version) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.send_email](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_configuration_set_name"></a> [configuration\_set\_name](#input\_configuration\_set\_name) | SES configuration set the SMTP user may use when sending mail. | `string` | `"lodge104-ses"` | no |
| <a name="input_domain"></a> [domain](#input\_domain) | Verified SES domain identity to scope the IAM user's sending permission to (e.g. lodge104.net). | `string` | n/a | yes |
| <a name="input_from_addresses"></a> [from\_addresses](#input\_from\_addresses) | From addresses (ses:FromAddress, StringLike patterns) the SMTP user may send as. | `list(string)` | n/a | yes |
| <a name="input_name"></a> [name](#input\_name) | Name for the IAM user used as the SES SMTP sender. | `string` | n/a | yes |
| <a name="input_region"></a> [region](#input\_region) | AWS region the SES domain identity was verified in. | `string` | n/a | yes |
| <a name="input_secret_name"></a> [secret\_name](#input\_secret\_name) | Name of the AWS Secrets Manager secret to store the generated SMTP username and password in. | `string` | n/a | yes |
| <a name="input_secret_recovery_window_in_days"></a> [secret\_recovery\_window\_in\_days](#input\_secret\_recovery\_window\_in\_days) | Number of days AWS Secrets Manager waits before permanently deleting the SMTP credentials secret after destruction. Set to 0 to delete immediately (useful for ephemeral/dev environments). | `number` | `0` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_access_key_id"></a> [access\_key\_id](#output\_access\_key\_id) | SES IAM access key ID for Fluent Mail. |
| <a name="output_secret_access_key"></a> [secret\_access\_key](#output\_secret\_access\_key) | SES IAM secret access key for Fluent Mail. |
| <a name="output_smtp_credentials_secret_arn"></a> [smtp\_credentials\_secret\_arn](#output\_smtp\_credentials\_secret\_arn) | ARN of the AWS Secrets Manager secret holding the SMTP username and password. |
| <a name="output_smtp_password"></a> [smtp\_password](#output\_smtp\_password) | SES SMTP password, derived from the IAM secret access key using AWS's SigV4-based algorithm. |
| <a name="output_smtp_username"></a> [smtp\_username](#output\_smtp\_username) | SES SMTP username (IAM access key ID). |
<!-- END OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
