# -----------------------------------------------------------------------------
# alb – internet-facing ALB in front of the osTicket ASG (CloudFront origin,
# origin.<env>.support.lodge104.net). Ingress is restricted to CloudFront's
# origin-facing prefix list; HTTP is redirected to HTTPS; targets are reached
# over HTTP inside the VPC (TLS terminates at the ALB).
#
# The ASG registers itself in the "app" target group (_modules/osticket-asg),
# so create_attachment is false here.
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
}

terraform {
  source = "tfr:///terraform-aws-modules/alb/aws?version=10.5.1"
}

dependency "vpc" {
  config_path = "../vpc"
  mock_outputs = {
    vpc_id         = "vpc-00000000000000000"
    public_subnets = ["subnet-00000000000000101", "subnet-00000000000000102", "subnet-00000000000000103"]
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

dependency "acm" {
  config_path = "../acm"
  mock_outputs = {
    acm_certificate_arn = "arn:aws:acm:${local.ctx.region}:123456789012:certificate/00000000-0000-0000-0000-000000000000"
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

inputs = {
  name    = local.ctx.name
  vpc_id  = dependency.vpc.outputs.vpc_id
  subnets = dependency.vpc.outputs.public_subnets

  enable_deletion_protection = local.ctx.is_prod
  drop_invalid_header_fields = true
  # Long enough for large attachment uploads / slow report exports.
  idle_timeout = 120

  security_group_name = "${local.ctx.name}-alb"
  security_group_ingress_rules = {
    https_from_cloudfront = {
      from_port      = 443
      to_port        = 443
      ip_protocol    = "tcp"
      description    = "HTTPS from CloudFront origin-facing IP ranges"
      prefix_list_id = local.ctx.region_vars.cloudfront_origin_facing_prefix_list_id
    }
    http_from_cloudfront = {
      from_port      = 80
      to_port        = 80
      ip_protocol    = "tcp"
      description    = "HTTP (redirected) from CloudFront origin-facing IP ranges"
      prefix_list_id = local.ctx.region_vars.cloudfront_origin_facing_prefix_list_id
    }
  }
  security_group_egress_rules = {
    vpc = {
      ip_protocol = "-1"
      cidr_ipv4   = local.ctx.env_vars.vpc_cidr
      description = "To targets inside the VPC"
    }
  }

  listeners = {
    http = {
      port     = 80
      protocol = "HTTP"
      redirect = {
        port        = "443"
        protocol    = "HTTPS"
        status_code = "HTTP_301"
      }
    }
    https = {
      port            = 443
      protocol        = "HTTPS"
      ssl_policy      = "ELBSecurityPolicy-TLS13-1-2-2021-06"
      certificate_arn = dependency.acm.outputs.acm_certificate_arn
      forward = {
        target_group_key = "app"
      }
    }
  }

  target_groups = {
    app = {
      name_prefix          = "ost-"
      protocol             = "HTTP"
      port                 = 80
      target_type          = "instance"
      deregistration_delay = 30
      create_attachment    = false

      # Sticky sessions are not required (osTicket keeps sessions in the
      # database) but keep a user's requests on one instance during a
      # rollout, which avoids double-loading assets from two AMIs.
      stickiness = {
        enabled         = true
        type            = "lb_cookie"
        cookie_duration = 3600
      }

      # /healthz.php is baked into the AMI: 200 only when PHP-FPM serves,
      # EFS is mounted and the bootstrap rendered ost-config.php. It does
      # not query Aurora (that would keep Serverless v2 from pausing).
      health_check = {
        enabled             = true
        path                = "/healthz.php"
        matcher             = "200"
        interval            = 15
        timeout             = 5
        healthy_threshold   = 2
        unhealthy_threshold = 3
      }
    }
  }
}
