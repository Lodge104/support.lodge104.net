variable "name" {
  description = "Unique CloudFront response headers policy name. Names are account-global."
  type        = string
}

variable "cache_control_value" {
  description = "Cache-Control header value forced onto every response using this policy. Set to null to not manage Cache-Control."
  type        = string
  default     = "public, max-age=31536000, immutable"
}

variable "security_headers" {
  description = <<-EOT
    Browser security headers added to every response using this policy (null = none).
      - hsts_*        Strict-Transport-Security (max-age; includeSubDomains; preload)
      - frame_option  X-Frame-Options: SAMEORIGIN or DENY. osTicket loads
                      some of its own pages in same-origin frames (e.g. the
                      print view), so keep SAMEORIGIN.
      - xss_filter    true => "X-XSS-Protection: 1; mode=block", false => "0".
      - referrer_policy  Referrer-Policy value (CloudFront-supported token).
    X-Content-Type-Options is always "nosniff".
  EOT
  type = object({
    hsts_max_age            = optional(number, 31536000)
    hsts_include_subdomains = optional(bool, true)
    hsts_preload            = optional(bool, true)
    frame_option            = optional(string, "SAMEORIGIN")
    xss_filter              = optional(bool, true)
    referrer_policy         = optional(string, "strict-origin-when-cross-origin")
  })
  default = null

  validation {
    condition     = var.security_headers == null ? true : contains(["SAMEORIGIN", "DENY"], var.security_headers.frame_option)
    error_message = "security_headers.frame_option must be SAMEORIGIN or DENY (ALLOW-FROM is obsolete and unsupported by CloudFront)."
  }
}

variable "permissions_policy" {
  description = "Permissions-Policy header value (null = not set). Example: \"camera=(), microphone=(), geolocation=(), usb=()\"."
  type        = string
  default     = null
}

variable "remove_headers" {
  description = "Origin response headers CloudFront strips before responding (e.g. [\"Server\", \"Server-Timing\"])."
  type        = list(string)
  default     = []
}
