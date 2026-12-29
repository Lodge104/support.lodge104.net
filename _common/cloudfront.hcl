# -----------------------------------------------------------------------------
# cloudfront – the public entry point: <env_domain> (prod: support.lodge104.net
# + www.support.lodge104.net) -> ALB origin origin.<env_domain> over HTTPS.
#
# osTicket is almost entirely dynamic and per-user, so the default behavior
# does not cache and forwards everything (managed CachingDisabled +
# AllViewer). Only versioned static assets (css/js/images, which osTicket
# requests with a ?v=<build> query string) are cached, keyed on the query
# string and honouring the origin's Cache-Control (set by Apache in the AMI).
#
# www.support.lodge104.net 301s to support.lodge104.net at the edge.
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals

  origin_read_timeout = try(local.ctx.env_vars.cloudfront_origin_read_timeout, 60)

  aliases = concat(
    [local.ctx.env_domain],
    local.ctx.env == "prod" ? ["www.${local.ctx.env_domain}"] : [],
  )

  # AWS managed policies (IDs are global and stable).
  caching_disabled_policy_id           = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad" # Managed-CachingDisabled
  all_viewer_origin_request_policy_id  = "216adef6-5c7f-47e4-b989-5492eafa07d3" # Managed-AllViewer
  origin_cache_control_qs_cache_policy = "4cc15a8a-d715-48a4-82b8-cc0b614638fe" # UseOriginCacheControlHeaders-QueryStrings

  static_paths = [
    "/css/*",
    "/js/*",
    "/images/*",
    "/assets/*",
    "/scp/css/*",
    "/scp/js/*",
    "/scp/images/*",
  ]
}

terraform {
  source = "tfr:///terraform-aws-modules/cloudfront/aws?version=6.8.0"
}

dependency "acm" {
  config_path = "../acm"
  mock_outputs = {
    acm_certificate_arn = "arn:aws:acm:${local.ctx.region}:123456789012:certificate/00000000-0000-0000-0000-000000000000"
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

dependency "security_headers" {
  config_path = "../cloudfront-security-headers"
  mock_outputs = {
    id = "mock-security-headers-policy-id"
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

dependency "waf" {
  config_path = "../cloudfront-waf"
  mock_outputs = {
    web_acl_arn = "arn:aws:wafv2:us-east-1:123456789012:global/webacl/mock/00000000-0000-0000-0000-000000000000"
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

inputs = {
  comment = "${local.ctx.project} ${local.ctx.env} distribution"
  aliases = local.aliases

  price_class         = "PriceClass_100" # US, Canada, Europe
  is_ipv6_enabled     = true
  http_version        = "http2and3"
  wait_for_deployment = false
  web_acl_id          = dependency.waf.outputs.web_acl_arn

  # No S3 origin. The module's default would create an origin access control
  # named "s3", which is unique per account, so only one env could apply.
  origin_access_control = {}

  viewer_certificate = {
    acm_certificate_arn      = dependency.acm.outputs.acm_certificate_arn
    minimum_protocol_version = "TLSv1.2_2021"
    ssl_support_method       = "sni-only"
  }

  origin = {
    alb = {
      domain_name = "origin.${local.ctx.env_domain}"
      custom_origin_config = {
        http_port                = 80
        https_port               = 443
        origin_protocol_policy   = "https-only"
        origin_ssl_protocols     = ["TLSv1.2"]
        origin_keepalive_timeout = 60
        origin_read_timeout      = local.origin_read_timeout
      }
    }
  }

  cloudfront_functions = {
    www-redirect = {
      name    = "${local.ctx.name}-www-redirect"
      comment = "301 www.<host> to <host>"
      publish = true
      code    = file("${get_repo_root()}/_common/cloudfront/www-redirect.js")
    }
  }

  default_cache_behavior = {
    target_origin_id           = "alb"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = local.caching_disabled_policy_id
    origin_request_policy_id   = local.all_viewer_origin_request_policy_id
    response_headers_policy_id = dependency.security_headers.outputs.id
    function_association = {
      viewer-request = { function_key = "www-redirect" }
    }
  }

  ordered_cache_behavior = [
    for path in local.static_paths : {
      path_pattern               = path
      target_origin_id           = "alb"
      viewer_protocol_policy     = "redirect-to-https"
      allowed_methods            = ["GET", "HEAD", "OPTIONS"]
      cached_methods             = ["GET", "HEAD"]
      compress                   = true
      cache_policy_id            = local.origin_cache_control_qs_cache_policy
      response_headers_policy_id = dependency.security_headers.outputs.id
      function_association = {
        viewer-request = { function_key = "www-redirect" }
      }
    }
  ]
}
