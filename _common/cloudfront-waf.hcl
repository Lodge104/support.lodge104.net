# -----------------------------------------------------------------------------
# cloudfront-waf – CloudFront-scoped WAF web ACL (login rate limit + AWS
# managed rule groups tuned for osTicket). Lives in us-east-1 like every
# CLOUDFRONT-scoped ACL.
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
}

terraform {
  source = "${get_repo_root()}//_modules/cloudfront-waf"
}

inputs = {
  name = "${local.ctx.name}-cloudfront"
}
