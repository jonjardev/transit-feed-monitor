# Runs without credentials: the provider is mocked.

mock_provider "google" {
  mock_resource "google_cloud_run_v2_service" {
    defaults = {
      uri = "https://service.example.run.app"
    }
  }
}

variables {
  project_id     = "test-project"
  image          = "example/app@sha256:0000000000000000000000000000000000000000000000000000000000000000"
  alert_email    = "alerts@example.com"
  repository_url = "https://github.com/example/transit-feed-monitor"
}

run "only_the_api_is_public" {
  assert {
    condition     = module.api.invoker == "allUsers" && module.api.ingress == "INGRESS_TRAFFIC_ALL"
    error_message = "The API should be public."
  }

  assert {
    condition     = module.checker.invoker == "serviceAccount:feed-scheduler@test-project.iam.gserviceaccount.com" && module.checker.ingress == "INGRESS_TRAFFIC_INTERNAL_ONLY"
    error_message = "Only the scheduler should be able to call the checker."
  }

  assert {
    condition     = google_cloud_scheduler_job.check.http_target[0].oidc_token[0].audience == module.checker.uri
    error_message = "The scheduler token must be issued for the checker."
  }
}

run "rejects_an_image_without_a_digest" {
  command = plan

  variables {
    image = "example/app:latest"
  }

  expect_failures = [var.image]
}

run "status_page_and_alert_share_one_limit" {
  command = plan

  variables {
    stale_after_seconds = 420
  }

  assert {
    condition     = module.api.env["STALE_AFTER_SECONDS"] == "420" && module.monitoring.stale_after_seconds == 420
    error_message = "The status page and the alert must use the same limit."
  }
}
