# response-headers-policy

CloudFront response headers policy: HSTS, `X-Content-Type-Options`, frame options, referrer policy, plus removal of `Server`/`X-Powered-By`.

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
| [aws_cloudfront_response_headers_policy.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudfront_response_headers_policy) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_cache_control_value"></a> [cache\_control\_value](#input\_cache\_control\_value) | Cache-Control header value forced onto every response using this policy. Set to null to not manage Cache-Control. | `string` | `"public, max-age=31536000, immutable"` | no |
| <a name="input_name"></a> [name](#input\_name) | Unique CloudFront response headers policy name. Names are account-global. | `string` | n/a | yes |
| <a name="input_permissions_policy"></a> [permissions\_policy](#input\_permissions\_policy) | Permissions-Policy header value (null = not set). Example: "camera=(), microphone=(), geolocation=(), usb=()". | `string` | `null` | no |
| <a name="input_remove_headers"></a> [remove\_headers](#input\_remove\_headers) | Origin response headers CloudFront strips before responding (e.g. ["Server", "Server-Timing"]). | `list(string)` | `[]` | no |
| <a name="input_security_headers"></a> [security\_headers](#input\_security\_headers) | Browser security headers added to every response using this policy (null = none).<br/>  - hsts\_*        Strict-Transport-Security (max-age; includeSubDomains; preload)<br/>  - frame\_option  X-Frame-Options: SAMEORIGIN or DENY. osTicket loads<br/>                  some of its own pages in same-origin frames (e.g. the<br/>                  print view), so keep SAMEORIGIN.<br/>  - xss\_filter    true => "X-XSS-Protection: 1; mode=block", false => "0".<br/>  - referrer\_policy  Referrer-Policy value (CloudFront-supported token).<br/>X-Content-Type-Options is always "nosniff". | <pre>object({<br/>    hsts_max_age            = optional(number, 31536000)<br/>    hsts_include_subdomains = optional(bool, true)<br/>    hsts_preload            = optional(bool, true)<br/>    frame_option            = optional(string, "SAMEORIGIN")<br/>    xss_filter              = optional(bool, true)<br/>    referrer_policy         = optional(string, "strict-origin-when-cross-origin")<br/>  })</pre> | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_id"></a> [id](#output\_id) | ID of the CloudFront response headers policy. |
<!-- END OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
