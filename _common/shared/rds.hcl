# -----------------------------------------------------------------------------
# Values shared between the rds and app stacks.
# -----------------------------------------------------------------------------

locals {
  # Database created in Aurora for osTicket. The Lightsail schema is named
  # `support.lodge104.net`; the migration imports it into this name instead
  # (mysqldump of one schema without --databases is name-agnostic).
  database_name = "osticket"

  # Aurora master user. osTicket itself connects as a dedicated user that the
  # instances (re)create idempotently at boot -- see _modules/osticket-asg.
  master_username = "supportadmin"
}
