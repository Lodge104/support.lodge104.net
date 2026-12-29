# -----------------------------------------------------------------------------
# ses – IAM user + SMTP credentials (Secrets Manager) for osTicket's outgoing
# mail account. The lodge104.net SES domain identity (DKIM) and the
# lodge104-ses configuration set already exist in the account.
#
# osTicket keeps SMTP credentials in its own database (Admin -> Emails ->
# <account> -> Outgoing), so after the first apply paste username/password
# from the secret there. Inbound mail stays on Google Workspace (IMAP +
# OAuth2 for support@lodge104.net).
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
}

terraform {
  source = "${get_repo_root()}//_modules/ses-smtp-user"
}

inputs = {
  name                   = "${local.ctx.name}-ses-smtp"
  domain                 = local.ctx.domain
  region                 = local.ctx.region
  from_addresses         = ["support@${local.ctx.domain}", "*@${local.ctx.env_domain}"]
  secret_name            = "${local.ctx.name}-ses-credentials"
  configuration_set_name = "lodge104-ses"

  secret_recovery_window_in_days = local.ctx.is_prod ? 7 : 0
}
