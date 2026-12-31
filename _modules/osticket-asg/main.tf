terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.72"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }
}

data "aws_region" "current" {}
data "aws_partition" "current" {}

locals {
  log_group_prefix = "/${var.name}/osticket"
  log_groups       = toset(["httpd-access", "httpd-error", "php-fpm", "bootstrap"])

  # Read by osticket-bootstrap on the instance (see
  # _modules/image-pipeline/files/osticket-bootstrap.sh). No secrets here:
  # passwords and the salt are fetched from Secrets Manager at boot.
  instance_config = {
    region               = data.aws_region.current.region
    env                  = var.env
    efs_id               = var.efs_id
    app_secret_arn       = aws_secretsmanager_secret.app.arn
    db_master_secret_arn = var.db_master_secret_arn
    db_host              = var.db_host
    db_name              = var.db_name
    db_user              = var.db_user
    table_prefix         = var.table_prefix
    allow_install        = var.allow_install
    auto_upgrade         = var.auto_upgrade
    helpdesk_name        = var.helpdesk_name
    helpdesk_url         = var.helpdesk_url
    system_email         = var.system_email
    admin_email          = var.admin_email
    admin_username       = var.admin_username
    timezone             = var.timezone
    log_group_prefix     = local.log_group_prefix
  }

  user_data = <<-EOT
    #cloud-config
    write_files:
      - path: /etc/osticket/instance.json
        owner: root:root
        permissions: "0600"
        encoding: b64
        content: ${base64encode(jsonencode(local.instance_config))}
  EOT

  # Tags the AMI deploy (scripts/ami-deploy.sh, _modules/github-oidc) relies
  # on: what its role may touch and the alarms that gate/roll back an instance refresh.
  rollout_tags = {
    "osticket:project"        = var.project
    "osticket:rollout-stage"  = var.env
    "osticket:rollout-alarms" = join(",", var.rollout_alarm_names)
  }
}

# -----------------------------------------------------------------------------
# Application secret: DB password for the osTicket user, SECRET_SALT and the
# initial admin password (first install only).
#
# SECRET_SALT encrypts stored credentials (plugin config, email passwords)
# and must never change once the database has data. For prod it is replaced
# by the Lightsail value before the first boot (docs/migration-lightsail.md),
# so the secret value is ignored after creation.
# -----------------------------------------------------------------------------
resource "random_password" "db" {
  length  = 32
  special = false
}

resource "random_password" "salt" {
  length  = 32
  special = false
}

resource "random_password" "admin" {
  length      = 24
  min_lower   = 2
  min_upper   = 2
  min_numeric = 2
  special     = false
}

# Accepted: the AWS-managed Secrets Manager key is enough here.
#tfsec:ignore:aws-ssm-secret-use-customer-key
resource "aws_secretsmanager_secret" "app" {
  name                    = "${var.name}-osticket"
  description             = "osTicket DB password, SECRET_SALT and initial admin password"
  recovery_window_in_days = var.secret_recovery_window_in_days
}

resource "aws_secretsmanager_secret_version" "app" {
  secret_id = aws_secretsmanager_secret.app.id
  secret_string = jsonencode({
    db_password    = random_password.db.result
    secret_salt    = random_password.salt.result
    admin_password = random_password.admin.result
  })

  lifecycle {
    ignore_changes = [secret_string]
  }
}

# -----------------------------------------------------------------------------
# Instance role
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "app" {
  name               = "${var.name}-osticket"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

resource "aws_iam_role_policy_attachment" "managed" {
  for_each = toset([
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore",
    "arn:${data.aws_partition.current.partition}:iam::aws:policy/CloudWatchAgentServerPolicy",
  ])
  role       = aws_iam_role.app.name
  policy_arn = each.value
}

data "aws_iam_policy_document" "app" {
  statement {
    sid       = "Secrets"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.app.arn, var.db_master_secret_arn]
  }

  statement {
    sid = "Efs"
    # ClientRootAccess: with IAM-authorized mounts EFS squashes root to
    # nobody otherwise, and the bootstrap (root) creates and owns directories.
    actions   = ["elasticfilesystem:ClientMount", "elasticfilesystem:ClientWrite", "elasticfilesystem:ClientRootAccess"]
    resources = [var.efs_arn]
  }
}

resource "aws_iam_role_policy" "app" {
  name   = "osticket"
  role   = aws_iam_role.app.id
  policy = data.aws_iam_policy_document.app.json
}

resource "aws_iam_instance_profile" "app" {
  name = "${var.name}-osticket"
  role = aws_iam_role.app.name
}

# -----------------------------------------------------------------------------
# Security groups: HTTP from the ALB only; NFS and MySQL ingress on the EFS
# and Aurora SGs from this SG.
# -----------------------------------------------------------------------------
resource "aws_security_group" "app" {
  name        = "${var.name}-osticket"
  description = "osTicket instances (HTTP from the ALB)"
  vpc_id      = var.vpc_id

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "app_http" {
  security_group_id            = aws_security_group.app.id
  description                  = "HTTP from the ALB"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = var.alb_security_group_id
}

# No NAT gateway: instances reach dnf mirrors, AWS APIs and Gmail/SES over
# their public IPs.
resource "aws_vpc_security_group_egress_rule" "app_all" {
  security_group_id = aws_security_group.app.id
  description       = "All egress (AWS APIs, SES, Gmail IMAP, EFS, Aurora)"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_ingress_rule" "efs" {
  security_group_id            = var.efs_security_group_id
  description                  = "NFS from osTicket instances"
  ip_protocol                  = "tcp"
  from_port                    = 2049
  to_port                      = 2049
  referenced_security_group_id = aws_security_group.app.id
}

resource "aws_vpc_security_group_ingress_rule" "db" {
  security_group_id            = var.db_security_group_id
  description                  = "MySQL from osTicket instances"
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
  referenced_security_group_id = aws_security_group.app.id
}

# -----------------------------------------------------------------------------
# Logs (the CloudWatch agent writes to these; retention is managed here).
# -----------------------------------------------------------------------------
# Accepted: CloudWatch Logs encrypts at rest with an AWS-owned key.
#tfsec:ignore:aws-cloudwatch-log-group-customer-key
resource "aws_cloudwatch_log_group" "app" {
  for_each          = local.log_groups
  name              = "${local.log_group_prefix}/${each.value}"
  retention_in_days = var.log_retention_in_days
}

# -----------------------------------------------------------------------------
# Launch template + ASG
#
# The AMI each environment should run is the pin parameter below. The deploy
# workflow (.github/workflows/ami-deploy.yml) sets it, applies the launch
# template so state records the image, then starts the instance refresh.
# Terraform creates launch template versions but never moves the ASG to one:
# the provider updates the ASG before it starts a refresh, which would leave
# auto-rollback with nothing older to return to.
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "ami" {
  name = var.ami_ssm_parameter
}

# Seeded with the newest image when the environment is created.
resource "aws_ssm_parameter" "ami_pin" {
  name        = "/${var.project}/${var.env}/ami-id"
  description = "AMI the ${var.env} osTicket ASG should run"
  type        = "String"
  value       = nonsensitive(data.aws_ssm_parameter.ami.insecure_value)

  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_launch_template" "app" {
  name                   = "${var.name}-osticket"
  update_default_version = true
  image_id               = nonsensitive(aws_ssm_parameter.ami_pin.value)
  user_data              = base64encode(local.user_data)

  tags = {
    Name                     = "${var.name}-osticket"
    "osticket:project"       = var.project
    "osticket:rollout-stage" = var.env
  }

  iam_instance_profile {
    arn = aws_iam_instance_profile.app.arn
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "disabled"
  }

  network_interfaces {
    associate_public_ip_address = true
    delete_on_termination       = true
    security_groups             = [aws_security_group.app.id]
  }

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size           = var.root_volume_size
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  monitoring {
    enabled = false
  }

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${var.name}-osticket" }
  }

  tag_specifications {
    resource_type = "volume"
    tags          = { Name = "${var.name}-osticket" }
  }
}

resource "aws_autoscaling_group" "app" {
  name                      = "${var.name}-osticket"
  vpc_zone_identifier       = var.subnet_ids
  min_size                  = var.min_size
  max_size                  = var.max_size
  desired_capacity          = var.desired_capacity
  health_check_type         = "ELB"
  health_check_grace_period = var.health_check_grace_period
  default_instance_warmup   = 120
  target_group_arns         = [var.target_group_arn]
  capacity_rebalance        = false
  wait_for_capacity_timeout = "20m"

  mixed_instances_policy {
    launch_template {
      launch_template_specification {
        launch_template_id = aws_launch_template.app.id
        version            = aws_launch_template.app.latest_version
      }

      dynamic "override" {
        for_each = var.instance_types
        content {
          instance_type = override.value
        }
      }
    }

    instances_distribution {
      on_demand_base_capacity                  = var.min_size
      on_demand_percentage_above_base_capacity = 100
      on_demand_allocation_strategy            = "prioritized"
    }
  }

  # Launch before terminate: capacity never drops below desired during a
  # refresh or a health replacement.
  instance_maintenance_policy {
    min_healthy_percentage = 100
    max_healthy_percentage = 200
  }

  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 100
      max_healthy_percentage = 200
      instance_warmup        = 120
      auto_rollback          = true
      skip_matching          = true

      dynamic "alarm_specification" {
        for_each = length(var.rollout_alarm_names) > 0 ? [1] : []
        content {
          alarms = var.rollout_alarm_names
        }
      }
    }
  }

  enabled_metrics = [
    "GroupDesiredCapacity",
    "GroupInServiceInstances",
    "GroupPendingInstances",
    "GroupTerminatingInstances",
    "GroupTotalInstances",
  ]

  dynamic "tag" {
    for_each = merge(
      { Name = "${var.name}-osticket" },
      local.rollout_tags,
      var.schedule == null ? {} : { Schedule = var.schedule },
    )
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = tag.key == "Name"
    }
  }

  # The deploy workflow owns the launch template version the group uses (it
  # sets it through gated instance refreshes). Tracking latest_version here
  # would let any apply start a refresh without the gate.
  lifecycle {
    ignore_changes = [
      mixed_instances_policy[0].launch_template[0].launch_template_specification[0].version,
      # Target tracking owns the live count; min_size/max_size bound it.
      desired_capacity,
    ]
  }

  depends_on = [
    aws_iam_role_policy.app,
    aws_vpc_security_group_ingress_rule.efs,
    aws_vpc_security_group_ingress_rule.db,
    aws_secretsmanager_secret_version.app,
  ]
}

resource "aws_autoscaling_policy" "cpu" {
  name                      = "cpu-target"
  autoscaling_group_name    = aws_autoscaling_group.app.name
  policy_type               = "TargetTrackingScaling"
  estimated_instance_warmup = 180

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = var.cpu_target
  }
}
