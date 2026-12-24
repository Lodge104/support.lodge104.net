locals {
  env = "prod"

  # The ACM certificate covers support.lodge104.net and www.support. from
  # the start (validated in the parent zone).
  app_domain_certificate = true

  # CloudFront aliases for support.lodge104.net / www.support. Stays false
  # until the Lightsail cutover: the Lightsail distribution still holds
  # those CNAMEs and CloudFront rejects duplicates (CNAMEAlreadyExists).
  # Flip to true during the cutover, then apply global/route53-prod-cutover
  # (docs/migration-lightsail.md).
  serves_app_domain = false

  # Environment-specific network and workload sizing.
  vpc_cidr = "10.32.0.0/16"

  # osTicket web tier (ASG). Graviton only -- the AMI is arm64. Two
  # instances across AZs; the rollout launches before it terminates.
  app = {
    instance_types   = ["t4g.medium", "t4g.large"]
    min_size         = 2
    max_size         = 4
    desired_capacity = 2
  }

  rds_instances = {
    writer  = { instance_class = "db.serverless" }
    reader1 = { instance_class = "db.serverless" }
  }

  rds_scaling = {
    min_capacity = 0.5
    max_capacity = 8
  }

  # Data-protection settings (RDS deletion protection, final snapshot,
  # 30-day backups, EFS backups) default from is_prod in the _common
  # fragments -- set rds_* here only to deviate from them.

  # Attachments bucket: adopt the existing Lightsail-era bucket (imported
  # into prod/us-east-1/attachments) so stored files keep their keys.
  attachments_bucket = "lodge104-osticket-attachments"

  # Email address subscribed to the alarm SNS topic (null = no subscription).
  alarm_email = null
}
