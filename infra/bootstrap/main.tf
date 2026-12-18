# Foundations that a person applies by hand: identities, permissions, the
# database and cost controls. CI cannot change anything in this stack, so a bad
# pipeline run can't grant itself more access.

locals {
  labels = {
    app        = "transit-feed-monitor"
    managed-by = "terraform"
    stack      = "bootstrap"
  }
}

resource "google_project_service" "enabled" {
  for_each = toset([
    "artifactregistry.googleapis.com",
    "billingbudgets.googleapis.com",
    "cloudscheduler.googleapis.com",
    "firestore.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "run.googleapis.com",
    "secretmanager.googleapis.com",
    "sts.googleapis.com",
  ])

  service            = each.value
  disable_on_destroy = false
}

# The bucket has to exist before Terraform can store state in it, so it is
# created with gcloud and adopted here.
import {
  to = google_storage_bucket.state
  id = var.state_bucket
}

resource "google_storage_bucket" "state" {
  #checkov:skip=CKV_GCP_62:Access logging would need a second bucket; audit logs record admin changes.
  name                        = var.state_bucket
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  versioning {
    enabled = true
  }

  lifecycle_rule {
    condition {
      num_newer_versions = 10
    }
    action {
      type = "Delete"
    }
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "google_artifact_registry_repository" "images" {
  #checkov:skip=CKV_GCP_84:Google-managed encryption is enough for an image built from public source.
  repository_id = "transit-feed-monitor"
  location      = var.region
  format        = "DOCKER"

  docker_config {
    immutable_tags = true
  }

  # Stay within the free storage allowance.
  cleanup_policies {
    id     = "keep-recent"
    action = "KEEP"
    most_recent_versions {
      keep_count = 3
    }
  }

  cleanup_policies {
    id     = "delete-older"
    action = "DELETE"
    condition {
      older_than = "604800s"
    }
  }

  depends_on = [google_project_service.enabled]
}

resource "google_firestore_database" "main" {
  # The free quota applies to one database per project; we use the default.
  name                    = "(default)"
  location_id             = var.region
  type                    = "FIRESTORE_NATIVE"
  delete_protection_state = "DELETE_PROTECTION_DISABLED"
  deletion_policy         = "DELETE"

  depends_on = [google_project_service.enabled]
}

# Only the container is managed here. The value is added with gcloud, which
# keeps it out of Terraform state.
resource "google_secret_manager_secret" "stm_api_key" {
  secret_id = "stm-api-key"

  replication {
    user_managed {
      replicas {
        location = var.region
      }
    }
  }

  depends_on = [google_project_service.enabled]
}

data "google_project" "current" {}

resource "google_billing_budget" "monthly" {
  provider = google.billing

  billing_account = var.billing_account
  display_name    = "transit-feed-monitor"

  budget_filter {
    projects = ["projects/${data.google_project.current.number}"]
  }

  amount {
    specified_amount {
      units = tostring(var.monthly_budget)
    }
  }

  dynamic "threshold_rules" {
    for_each = [0.5, 1.0]
    content {
      threshold_percent = threshold_rules.value
    }
  }

  depends_on = [google_project_service.enabled]
}
