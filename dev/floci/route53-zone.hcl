# Dev-only override of _common/route53-zone.hcl: Floci has no key-signing keys.
inputs = {
  enable_dnssec = false
}
