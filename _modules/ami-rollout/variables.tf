variable "name" {
  description = "Resource name prefix, e.g. net-lodge104-support-global."
  type        = string
}

variable "project" {
  description = "Project name; matches the osticket:project tag and the ASG names <project>-<env>-osticket."
  type        = string
}

variable "pipeline_name" {
  description = "Image Builder pipeline/recipe name whose AVAILABLE images start a rollout."
  type        = string
}

variable "initial_stages" {
  description = "Stages (osticket:rollout-stage tag) that receive a new AMI as soon as it is built."
  type        = list(string)
  default     = ["dev", "test"]
}

variable "promotions" {
  description = "Stage -> next stage. A successful refresh in the key stage promotes its image to the value stage."
  type        = map(string)
  default     = { test = "prod" }
}

variable "bake_time_seconds" {
  description = "Time the refreshed group must stay healthy (alarms OK) before a refresh succeeds and promotes."
  type        = number
  default     = 1800
}

variable "instance_warmup_seconds" {
  type    = number
  default = 120
}

variable "notification_emails" {
  type    = list(string)
  default = []
}
