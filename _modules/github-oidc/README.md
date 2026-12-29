# github-oidc

Keyless AWS access for the AMI deploy workflow. GitHub issues a signed OIDC token per job and AWS STS exchanges it for temporary credentials; no access keys are stored anywhere.

A role can only be assumed when the token matches **all** of: this repository and organization (immutable IDs), the `main` branch, the role's GitHub environment, and `.github/workflows/ami-deploy-env.yml`. Pull requests, forks, other branches and other workflows are refused.

The role can write the environment's AMI pin, its `app` state, new versions of its launch template and start its instance refresh. Note that it can **read** the `app` state, which holds the DB password and `SECRET_SALT`, so and new launch template versions decide what runs on the instances. Treat anything merged to `main` as privileged code.

<!-- BEGINNING OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
<!-- END OF PRE-COMMIT-TERRAFORM DOCS HOOK -->

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.72 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | 6.75.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_iam_openid_connect_provider.github](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_openid_connect_provider) | resource |
| [aws_iam_role.deploy](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.deploy](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.deploy](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_ami_ssm_parameter"></a> [ami\_ssm\_parameter](#input\_ami\_ssm\_parameter) | SSM parameter Image Builder writes the newest AMI ID to. | `string` | n/a | yes |
| <a name="input_branch"></a> [branch](#input\_branch) | Only workflows running from this protected branch may deploy. | `string` | `"main"` | no |
| <a name="input_environments"></a> [environments](#input\_environments) | Environments that get a deploy role; names match the GitHub environments. | `set(string)` | <pre>[<br/>  "test",<br/>  "prod"<br/>]</pre> | no |
| <a name="input_github_owner"></a> [github\_owner](#input\_github\_owner) | n/a | `string` | n/a | yes |
| <a name="input_github_owner_id"></a> [github\_owner\_id](#input\_github\_owner\_id) | Immutable organization ID (gh api repos/<owner>/<repo> --jq .owner.id). | `string` | n/a | yes |
| <a name="input_github_repository"></a> [github\_repository](#input\_github\_repository) | n/a | `string` | n/a | yes |
| <a name="input_github_repository_id"></a> [github\_repository\_id](#input\_github\_repository\_id) | Immutable repository ID (gh api repos/<owner>/<repo> --jq .id). | `string` | n/a | yes |
| <a name="input_project"></a> [project](#input\_project) | Project name; prefixes role, resource and parameter names. | `string` | n/a | yes |
| <a name="input_state_bucket"></a> [state\_bucket](#input\_state\_bucket) | n/a | `string` | n/a | yes |
| <a name="input_workflow_path"></a> [workflow\_path](#input\_workflow\_path) | The only workflow file whose jobs may assume the roles. | `string` | `".github/workflows/ami-deploy-env.yml"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_role_arns"></a> [role\_arns](#output\_role\_arns) | Set each as the AWS\_ROLE\_ARN secret of the matching GitHub environment. |
<!-- END_TF_DOCS -->