# Dev-only override of _common/alb.hcl. Floci stores no prefix-list rules and
# there is no CloudFront in front, so the ALB serves plain HTTP, published as
# http://localhost:8080 (compose.yaml).
inputs = {
  security_group_ingress_rules = {
    http = {
      from_port   = 80
      to_port     = 80
      ip_protocol = "tcp"
      cidr_ipv4   = "0.0.0.0/0"
    }
  }

  listeners = {
    http = {
      port     = 80
      protocol = "HTTP"
      forward = {
        target_group_key = "app"
      }
    }
  }
}
