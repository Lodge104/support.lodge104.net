variable "name" {
  description = "Resource name prefix, e.g. net-lodge104-support-dev."
  type        = string
}

variable "alb_arn_suffix" {
  type = string
}

variable "target_group_arn_suffix" {
  type = string
}

variable "db_cluster_id" {
  type = string
}

variable "efs_id" {
  type = string
}

variable "alarm_email" {
  description = "Email subscribed to the alarm topic (null = none)."
  type        = string
  default     = null
}

variable "alarm_topic_name" {
  description = "Existing unencrypted SNS topic the alarms notify (null = this module's topic)."
  type        = string
  default     = null
}

variable "target_5xx_threshold" {
  description = "Target 5xx responses per minute that count as breaching."
  type        = number
  default     = 5
}

variable "latency_p95_seconds" {
  type    = number
  default = 3
}

variable "db_connections_threshold" {
  type    = number
  default = 200
}

variable "schedule" {
  description = "Value of the Schedule tag (null = always running)."
  type        = string
  default     = null
}
