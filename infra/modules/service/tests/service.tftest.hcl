mock_provider "google" {}

variables {
  name                  = "example"
  region                = "northamerica-northeast1"
  image                 = "example/app@sha256:0000000000000000000000000000000000000000000000000000000000000000"
  service_account_email = "example@test-project.iam.gserviceaccount.com"
  invoker               = "serviceAccount:caller@test-project.iam.gserviceaccount.com"
}

run "private_service_can_use_a_secret_and_scales_to_zero" {
  command = plan

  variables {
    secret_env = { KEY = "example-secret" }
  }

  assert {
    condition     = google_cloud_run_v2_service.this.ingress == "INGRESS_TRAFFIC_INTERNAL_ONLY"
    error_message = "A private service should only accept internal traffic."
  }

  assert {
    condition     = google_cloud_run_v2_service.this.template[0].scaling[0].min_instance_count == 0
    error_message = "An idle service should cost nothing."
  }
}

run "public_service_cannot_hold_a_secret" {
  command = plan

  variables {
    invoker    = "allUsers"
    secret_env = { KEY = "example-secret" }
  }

  expect_failures = [var.secret_env]
}
