variable "project_id" {
  description = "Existing GCP project to deploy into."
  type        = string
}

variable "region" {
  description = "Region for all regional resources."
  type        = string
  default     = "northamerica-northeast1"
}

variable "state_bucket" {
  description = "Name of the state bucket created in the setup steps."
  type        = string
}

variable "billing_account" {
  description = "Billing account ID for the budget alert."
  type        = string
}

variable "monthly_budget" {
  description = "Budget in the billing account's currency. Sends email only; it does not cap spending."
  type        = number
  default     = 5
}

variable "github_repository_id" {
  description = "Numeric ID of the GitHub repository. Unlike the name, it can never be reused by someone else."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.github_repository_id))
    error_message = "Use the numeric ID, not owner/name."
  }
}
