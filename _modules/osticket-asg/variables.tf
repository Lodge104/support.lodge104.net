variable "name" {
  description = "Resource name prefix, e.g. net-lodge104-support-dev."
  type        = string
}

variable "project" {
  description = "Project name; tags the ASG for the AMI deploy."
  type        = string
}

variable "env" {
  description = "Environment (dev/test/prod). Also the rollout stage tag."
  type        = string
}

variable "schedule" {
  description = "Value of the Schedule tag (null = always running)."
  type        = string
  default     = null
}

# --- network -------------------------------------------------------------------
variable "vpc_id" {
  type = string
}

variable "subnet_ids" {
  description = "Subnets for the instances (public subnets: there is no NAT gateway)."
  type        = list(string)
}

variable "alb_security_group_id" {
  type = string
}

variable "target_group_arn" {
  type = string
}

variable "efs_id" {
  type = string
}

variable "efs_arn" {
  type = string
}

variable "efs_security_group_id" {
  type = string
}

variable "db_security_group_id" {
  type = string
}

# --- capacity ------------------------------------------------------------------
variable "instance_types" {
  description = "Graviton instance types, in priority order."
  type        = list(string)
}

variable "min_size" {
  type = number
}

variable "max_size" {
  type = number
}

variable "desired_capacity" {
  type = number
}

variable "cpu_target" {
  description = "Target average CPU % for target-tracking scaling."
  type        = number
  default     = 60
}

variable "health_check_grace_period" {
  description = "Seconds before ELB health counts (bootstrap may wait for a paused Aurora to resume)."
  type        = number
  default     = 600
}

variable "root_volume_size" {
  type    = number
  default = 16
}

variable "ami_ssm_parameter" {
  description = "SSM parameter with the newest AMI ID. Only seeds the environment's AMI pin on creation."
  type        = string
}

variable "rollout_alarm_names" {
  description = "CloudWatch alarms that fail and roll back an instance refresh."
  type        = list(string)
  default     = []
}

# --- osTicket ------------------------------------------------------------------
variable "db_host" {
  type = string
}

variable "db_name" {
  type = string
}

variable "db_user" {
  type    = string
  default = "osticket"
}

variable "db_master_secret_arn" {
  description = "RDS-managed master user secret (used at boot to create/refresh the osTicket DB user)."
  type        = string
}

variable "table_prefix" {
  type    = string
  default = "ost_"
}

variable "allow_install" {
  description = "Run the osTicket installer when the database is empty (dev/test). Prod imports the Lightsail data instead."
  type        = bool
  default     = false
}

variable "auto_upgrade" {
  description = "Apply pending osTicket schema upgrades at boot."
  type        = bool
  default     = true
}

variable "helpdesk_name" {
  type    = string
  default = "Lodge 104 Support"
}

variable "helpdesk_url" {
  type = string
}

variable "system_email" {
  description = "Default system email (first install only)."
  type        = string
}

variable "admin_email" {
  description = "Admin email (first install; also ADMIN_EMAIL in ost-config.php)."
  type        = string
}

variable "admin_username" {
  description = "Initial admin username (first install only)."
  type        = string
  default     = "lodgeadmin"
}

variable "timezone" {
  type    = string
  default = "America/Chicago"
}

# --- misc ----------------------------------------------------------------------
variable "log_retention_in_days" {
  type    = number
  default = 30
}

variable "secret_recovery_window_in_days" {
  type    = number
  default = 7
}
