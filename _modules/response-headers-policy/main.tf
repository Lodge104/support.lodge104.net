terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.72"
    }
  }
}

locals {
  has_custom_headers = var.cache_control_value != null || var.permissions_policy != null
}

resource "aws_cloudfront_response_headers_policy" "this" {
  name = var.name

  # Custom headers: forced Cache-Control (static assets) and/or
  # Permissions-Policy. Block omitted when neither is set.
  dynamic "custom_headers_config" {
    for_each = local.has_custom_headers ? [1] : []
    content {
      dynamic "items" {
        for_each = var.cache_control_value == null ? [] : [var.cache_control_value]
        content {
          header   = "Cache-Control"
          value    = items.value
          override = true
        }
      }

      dynamic "items" {
        for_each = var.permissions_policy == null ? [] : [var.permissions_policy]
        content {
          header   = "Permissions-Policy"
          value    = items.value
          override = true
        }
      }
    }
  }

  # Browser security headers. Every header overrides whatever the origin sends
  # so responses are consistent (and never duplicated) across all paths.
  dynamic "security_headers_config" {
    for_each = var.security_headers == null ? [] : [var.security_headers]
    content {
      strict_transport_security {
        access_control_max_age_sec = security_headers_config.value.hsts_max_age
        include_subdomains         = security_headers_config.value.hsts_include_subdomains
        preload                    = security_headers_config.value.hsts_preload
        override                   = true
      }

      frame_options {
        frame_option = security_headers_config.value.frame_option
        override     = true
      }

      # protection=true + mode_block=true => "1; mode=block";
      # both false => "0".
      xss_protection {
        protection = security_headers_config.value.xss_filter
        mode_block = security_headers_config.value.xss_filter
        override   = true
      }

      content_type_options {
        override = true
      }

      referrer_policy {
        referrer_policy = security_headers_config.value.referrer_policy
        override        = true
      }
    }
  }

  # Headers stripped from the origin response (information disclosure).
  dynamic "remove_headers_config" {
    for_each = length(var.remove_headers) == 0 ? [] : [var.remove_headers]
    content {
      dynamic "items" {
        for_each = remove_headers_config.value
        content {
          header = items.value
        }
      }
    }
  }
}
