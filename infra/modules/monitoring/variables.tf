variable "project_id" {
  description = "Project that holds the monitoring resources."
  type        = string
}

variable "api_service" {
  description = "Cloud Run service name of the public API."
  type        = string
}

variable "api_uri" {
  description = "URL of the public API."
  type        = string
}

variable "checker_service" {
  description = "Cloud Run service name of the checker."
  type        = string
}

variable "alert_email" {
  description = "Address that receives alerts."
  type        = string
  sensitive   = true
}

variable "stale_after_seconds" {
  description = "Feed age that triggers the alert."
  type        = number
}

variable "runbook_url" {
  description = "Link included in every alert."
  type        = string
}
