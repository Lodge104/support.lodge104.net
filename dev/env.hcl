locals {
  env = "dev"

  # Environment-specific network and workload sizing.
  vpc_cidr = "10.30.0.0/16"

  # osTicket web tier (ASG). Graviton only -- the AMI is arm64.
  app = {
    instance_types   = ["t4g.small", "t4g.medium"]
    min_size         = 1
    max_size         = 1 # /mnt/efs is not shared on Floci
    desired_capacity = 1
  }

  rds_instances = {
    writer = { instance_class = "db.serverless" }
  }

  rds_scaling = {
    min_capacity             = 0
    max_capacity             = 2
    seconds_until_auto_pause = 300
  }
}
