locals {
  env = "prod"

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

  # Disaster-recovery copy of the attachments (Glacier Deep Archive).
  attachments_replica_region = "us-west-1"

  # Alarms notify the shared account topic (Slack, email, SMS).
  alarm_topic_name = "lodge104-lambda"
}
