variable "project_id" {
  description = "GCP project to deploy into."
  type        = string
}

variable "region" {
  description = "Region for all regional resources."
  type        = string
  default     = "northamerica-northeast1"
}

variable "image" {
  description = "Image built by the pipeline, referenced by digest."
  type        = string

  validation {
    condition     = can(regex("@sha256:[0-9a-f]{64}$", var.image))
    error_message = "Reference the image by digest, for example name@sha256:..."
  }
}

variable "alert_email" {
  description = "Address that receives alerts."
  type        = string
  sensitive   = true
}

variable "repository_url" {
  description = "Public URL of this repository, used to link alerts to the runbook."
  type        = string
}

variable "stale_after_seconds" {
  description = "Feed age that counts as stale, on the status page and in the alert."
  type        = number
  default     = 300

  validation {
    condition     = var.stale_after_seconds >= 60 && floor(var.stale_after_seconds) == var.stale_after_seconds
    error_message = "Use a whole number of at least 60 seconds."
  }
}
