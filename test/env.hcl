locals {
  env = "test"

  # Environment-specific network and workload sizing.
  vpc_cidr = "10.31.0.0/16"

  # osTicket web tier (ASG). Graviton only -- the AMI is arm64. Two
  # instances so the blue/green rollout is exercised the same way as prod.
  app = {
    instance_types   = ["t4g.small", "t4g.medium"]
    min_size         = 2
    max_size         = 4
    desired_capacity = 2
  }

  rds_instances = {
    writer = { instance_class = "db.serverless" }
  }

  rds_scaling = {
    min_capacity             = 0
    max_capacity             = 4
    seconds_until_auto_pause = 600
  }

  # Alarms notify the shared account topic (Slack, email, SMS).
  alarm_topic_name = "lodge104-lambda"

  # Test runs only Saturday and Sunday (America/New_York), via the shared
  # lodge104-env-scheduler, which acts on the Schedule tag. Weekends also
  # covers the Sunday 00:17 AMI deploy.
  schedule = "weekends"
}
