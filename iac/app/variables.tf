variable "ssh_host" {
  description = "Host to deploy to."
  type        = string
}

variable "registry" {
  description = "ECR registry that holds the app image."
  type        = string
  default     = "313336455033.dkr.ecr.eu-west-1.amazonaws.com"
}

variable "image_tag" {
  description = "Tag of the app image in ECR to deploy."
  type        = string
}

variable "smtp_host" {
  description = "SMTP server the app sends mail through."
  type        = string
}

variable "smtp_username" {
  description = "Username for the SMTP server."
  type        = string
}

variable "smtp_password" {
  description = "Password for the SMTP server."
  type        = string
  sensitive   = true
}

variable "app_aws_access_key_id" {
  description = "Access key ID of the app's AWS runtime user."
  type        = string
  sensitive   = true
  nullable    = false

  validation {
    condition     = trimspace(var.app_aws_access_key_id) != ""
    error_message = "The app's AWS access key ID must be set."
  }
}

variable "app_aws_secret_access_key" {
  description = "Secret access key of the app's AWS runtime user."
  type        = string
  sensitive   = true
  nullable    = false

  validation {
    condition     = trimspace(var.app_aws_secret_access_key) != ""
    error_message = "The app's AWS secret access key must be set."
  }
}

variable "hetzner_backup_window" {
  description = "UTC Hetzner backup window in HH-HH format."
  type        = string

  validation {
    condition     = can(regex("^\\d{2}-\\d{2}$", var.hetzner_backup_window))
    error_message = "Hetzner backup window must use HH-HH format."
  }
}
