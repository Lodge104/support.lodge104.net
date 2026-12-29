# -----------------------------------------------------------------------------
# Values shared between the image pipeline (global/ami-pipeline), the app
# stacks (<env>/<region>/app) and the deploy role (global/github-oidc).
# -----------------------------------------------------------------------------

locals {
  # SSM parameter the Image Builder distribution writes the newest AMI ID to.
  # The Image Builder service-linked role can only write under /imagebuilder/.
  ami_ssm_parameter = "/imagebuilder/net-lodge104-support/latest"

  # Patch-only version streams baked into the AMI. The weekly build picks up
  # the newest patch release inside each stream; moving to a new minor is a
  # deliberate change here.
  osticket_minor = "1.18" # newest v1.18.x GitHub release, sha256-verified
  php_stream     = "8.4"  # AL2023 php8.4-* packages (8.4.x patches only)

  # osTicket-plugins commit the plugins (storage-s3, storage-fs, auth-oauth2,
  # audit, ...) are built from. The repo has no releases, so this is pinned
  # to a reviewed commit on `develop`; bump it by hand.
  osticket_plugins_ref = "67a1450f2f79cec0524385de6ad35207369f32e4"

  # Web root on the instances.
  web_root = "/var/www/osticket"

  # Plugins baked into the AMI. Folder vs .phar must match the install_path
  # the Lightsail database recorded (include/plugins/<name> or <name>.phar),
  # otherwise osTicket treats the plugin as missing after the migration.
  plugin_dirs  = ["storage-s3", "auth-oauth2"]
  plugin_phars = ["audit"]

  # osTicket database settings (the Lightsail database uses the same prefix).
  db_user      = "osticket"
  table_prefix = "ost_"

  # First-install values (dev/test only; prod keeps the Lightsail settings).
  helpdesk_name  = "Lodge 104 Support"
  admin_email    = "webmaster@lodge104.net"
  admin_username = "lodgeadmin"
  timezone       = "America/Chicago"
}
