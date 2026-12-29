variable "project" {
  description = "Project name; prefixes role, resource and parameter names."
  type        = string
}

variable "environments" {
  description = "Environments that get a deploy role; names match the GitHub environments."
  type        = set(string)
  default     = ["test", "prod"]
}

variable "github_owner" {
  type = string
}

variable "github_owner_id" {
  description = "Immutable organization ID (gh api repos/<owner>/<repo> --jq .owner.id)."
  type        = string
}

variable "github_repository" {
  type = string
}

variable "github_repository_id" {
  description = "Immutable repository ID (gh api repos/<owner>/<repo> --jq .id)."
  type        = string
}

variable "branch" {
  description = "Only workflows running from this protected branch may deploy."
  type        = string
  default     = "main"
}

variable "workflow_path" {
  description = "The only workflow file whose jobs may assume the roles."
  type        = string
  default     = ".github/workflows/ami-deploy-env.yml"
}

variable "state_bucket" {
  type = string
}

variable "ami_ssm_parameter" {
  description = "SSM parameter Image Builder writes the newest AMI ID to."
  type        = string
}
