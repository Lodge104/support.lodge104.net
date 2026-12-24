# -----------------------------------------------------------------------------
# cloudfront-security-headers – response headers policy attached to every
# CloudFront behavior (HSTS, X-Frame-Options, nosniff, Referrer-Policy,
# Permissions-Policy; strips Server).
#
# No Cache-Control override: osTicket's dynamic pages send their own
# no-store headers and Apache sets long-lived Cache-Control on static assets.
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
}

terraform {
  source = "${get_repo_root()}//_modules/response-headers-policy"
}

inputs = {
  name = "${local.ctx.name}-security-headers"

  cache_control_value = null

  security_headers = {
    hsts_max_age = 31536000
    # lodge104.net hosts other apps; keep HSTS scoped to these hostnames.
    hsts_include_subdomains = false
    hsts_preload            = false
    frame_option            = "SAMEORIGIN"
    xss_filter              = false
    referrer_policy         = "strict-origin-when-cross-origin"
  }

  permissions_policy = "camera=(), microphone=(), geolocation=(), usb=()"

  remove_headers = ["Server", "X-Powered-By"]
}
