output "github_variables" {
  description = "Set these as repository variables in GitHub Actions."
  value = {
    GCP_PROJECT_ID        = var.project_id
    GCP_REGION            = var.region
    TF_STATE_BUCKET       = google_storage_bucket.state.name
    PLAN_WIF_PROVIDER     = google_iam_workload_identity_pool_provider.github["plan"].name
    PLAN_SERVICE_ACCOUNT  = google_service_account.ci["plan"].email
    APPLY_WIF_PROVIDER    = google_iam_workload_identity_pool_provider.github["apply"].name
    APPLY_SERVICE_ACCOUNT = google_service_account.ci["apply"].email
  }
}
