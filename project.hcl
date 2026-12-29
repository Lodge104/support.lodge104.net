locals {
  # Project-level constants shared across every environment and region.
  project_name = "net-lodge104-support"
  domain       = "lodge104.net"

  # Hostname label under <domain>: prod serves support.<domain> from its own
  # hosted zone (delegated from <domain> by global/route53-delegation); other
  # envs get <env>.support.<domain>, delegated from the prod zone.
  app_label = "support"
}
