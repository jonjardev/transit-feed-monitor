variable "name" {
  description = "Cloud Run service name."
  type        = string
}

variable "region" {
  description = "Cloud Run region."
  type        = string
}

variable "image" {
  description = "Container image to run. Use a digest so that every deploy is traceable."
  type        = string
}

variable "service_account_email" {
  description = "Identity the container runs as."
  type        = string
}

variable "invoker" {
  description = "Who may call the service: an IAM member, or allUsers to make it public."
  type        = string
}

variable "env" {
  description = "Plain environment variables."
  type        = map(string)
  default     = {}
}

variable "secret_env" {
  description = "Environment variables read from Secret Manager, as variable name to secret ID."
  type        = map(string)
  default     = {}

  validation {
    condition     = var.invoker != "allUsers" || length(var.secret_env) == 0
    error_message = "A public service can't hold secrets. Move the work that needs them to a private service."
  }
}

variable "max_instances" {
  description = "Upper limit on instances. This is the main control on cost."
  type        = number
  default     = 1
}
