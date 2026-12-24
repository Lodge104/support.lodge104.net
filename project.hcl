locals {
  # Project-level constants shared across every environment and region.
  project_name = "net-lodge104-support"
  domain       = "lodge104.net"

  # Hostname label under <domain>: prod serves support.<domain>; every env
  # also gets its own delegated zone <env>.support.<domain>.
  app_label = "support"

  # Existing public hosted zone for the apex domain (DNSSEC signing). The
  # per-env zones are delegated from here (global/route53-env-delegation) and
  # the prod cutover records live here too (global/route53-prod-cutover).
  parent_zone_id = "Z02518842QX1X2K88785A"
}
