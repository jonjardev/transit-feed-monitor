terraform {
  required_version = "~> 1.17"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.12"
    }
  }

  backend "gcs" {
    prefix = "live"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region

  default_labels = {
    app        = "transit-feed-monitor"
    managed-by = "terraform"
    stack      = "live"
  }
}
