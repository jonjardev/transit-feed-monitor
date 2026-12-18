# GitHub Actions signs in with short-lived tokens, so there is no key to leak.
#
#   plan   any workflow in this repository   read-only
#   apply  main branch + "production" only   can deploy
#
# Each has its own pool, so a token accepted for plan can never act as apply.

locals {
  github_access = {
    plan  = "assertion.repository_id == '${var.github_repository_id}'"
    apply = "assertion.repository_id == '${var.github_repository_id}' && assertion.ref == 'refs/heads/main' && assertion.environment == 'production'"
  }

  ci_roles = {
    plan = [
      "roles/cloudscheduler.viewer",
      "roles/logging.viewer",
      "roles/monitoring.viewer",
      "roles/run.viewer",
    ]
    apply = [
      "roles/cloudscheduler.admin",
      "roles/logging.configWriter",
      "roles/monitoring.editor",
      "roles/run.admin",
    ]
  }

  ci_role_bindings = merge([
    for name, roles in local.ci_roles : {
      for role in roles : "${name}:${role}" => { name = name, role = role }
    }
  ]...)
}

resource "google_iam_workload_identity_pool" "github" {
  for_each = local.github_access

  workload_identity_pool_id = "github-${each.key}"

  depends_on = [google_project_service.enabled]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  for_each = local.github_access

  workload_identity_pool_id          = google_iam_workload_identity_pool.github[each.key].workload_identity_pool_id
  workload_identity_pool_provider_id = "github"
  attribute_condition                = each.value

  attribute_mapping = {
    "google.subject" = "assertion.sub"
  }

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

resource "google_service_account" "ci" {
  for_each = local.github_access

  account_id   = "github-${each.key}"
  display_name = "GitHub Actions: terraform ${each.key}"
}

resource "google_service_account_iam_member" "github" {
  for_each = local.github_access

  service_account_id = google_service_account.ci[each.key].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github[each.key].name}/*"
}

resource "google_project_iam_member" "ci" {
  for_each = local.ci_role_bindings

  project = var.project_id
  role    = each.value.role
  member  = google_service_account.ci[each.value.name].member
}

# Both can read the live stack's state; only apply can write it.
resource "google_storage_bucket_iam_member" "ci_state" {
  for_each = {
    plan  = "roles/storage.objectViewer"
    apply = "roles/storage.objectAdmin"
  }

  bucket = google_storage_bucket.state.name
  role   = each.value
  member = google_service_account.ci[each.key].member

  condition {
    title      = "live-state-only"
    expression = "resource.type != 'storage.googleapis.com/Object' || resource.name.startsWith('projects/_/buckets/${var.state_bucket}/objects/live/')"
  }
}

resource "google_artifact_registry_repository_iam_member" "apply_images" {
  location   = google_artifact_registry_repository.images.location
  repository = google_artifact_registry_repository.images.name
  role       = "roles/artifactregistry.writer"
  member     = google_service_account.ci["apply"].member
}

# Lets apply deploy services that run as these three identities, and no others.
resource "google_service_account_iam_member" "apply_act_as" {
  for_each = {
    api       = google_service_account.api.name
    checker   = google_service_account.checker.name
    scheduler = google_service_account.scheduler.name
  }

  service_account_id = each.value
  role               = "roles/iam.serviceAccountUser"
  member             = google_service_account.ci["apply"].member
}
