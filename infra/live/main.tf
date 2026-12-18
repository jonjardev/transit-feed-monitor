# Everything here is deployed by CI. The identities, secret and database it
# refers to are created by the bootstrap stack.

locals {
  service_account = {
    for name in ["api", "checker", "scheduler"] :
    name => "feed-${name}@${var.project_id}.iam.gserviceaccount.com"
  }
}

module "api" {
  source = "../modules/service"

  name                  = "feed-api"
  region                = var.region
  image                 = var.image
  service_account_email = local.service_account.api
  invoker               = "allUsers"
  max_instances         = 2

  env = {
    ROLE                 = "api"
    STALE_AFTER_SECONDS  = var.stale_after_seconds
    GOOGLE_CLOUD_PROJECT = var.project_id
  }
}

module "checker" {
  source = "../modules/service"

  name                  = "feed-checker"
  region                = var.region
  image                 = var.image
  service_account_email = local.service_account.checker
  invoker               = "serviceAccount:${local.service_account.scheduler}"

  env = {
    ROLE                 = "checker"
    GOOGLE_CLOUD_PROJECT = var.project_id
  }
  secret_env = {
    STM_API_KEY = "stm-api-key"
  }
}

resource "google_cloud_scheduler_job" "check" {
  name             = "check-feeds"
  region           = var.region
  description      = "Checks every transit feed."
  schedule         = "*/5 * * * *"
  time_zone        = "Etc/UTC"
  attempt_deadline = "60s"

  http_target {
    http_method = "POST"
    uri         = "${module.checker.uri}/check"

    oidc_token {
      service_account_email = local.service_account.scheduler
      audience              = module.checker.uri
    }
  }
}

module "monitoring" {
  source = "../modules/monitoring"

  project_id          = var.project_id
  api_service         = module.api.name
  api_uri             = module.api.uri
  checker_service     = module.checker.name
  alert_email         = var.alert_email
  stale_after_seconds = var.stale_after_seconds
  runbook_url         = "${var.repository_url}/blob/main/docs/runbook.md"
}
