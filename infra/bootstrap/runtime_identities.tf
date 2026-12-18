# One identity per component, each with only what it needs.

resource "google_service_account" "api" {
  account_id   = "feed-api"
  display_name = "Public API: reads feed status"
}

resource "google_service_account" "checker" {
  account_id   = "feed-checker"
  display_name = "Checker: reads the STM key, writes feed status"
}

resource "google_service_account" "scheduler" {
  account_id   = "feed-scheduler"
  display_name = "Scheduler: invokes the checker"
}

resource "google_project_iam_member" "api_firestore" {
  project = var.project_id
  role    = "roles/datastore.viewer"
  member  = google_service_account.api.member
}

resource "google_project_iam_member" "checker_firestore" {
  project = var.project_id
  role    = "roles/datastore.user"
  member  = google_service_account.checker.member
}

resource "google_secret_manager_secret_iam_member" "checker_key" {
  secret_id = google_secret_manager_secret.stm_api_key.id
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.checker.member
}
