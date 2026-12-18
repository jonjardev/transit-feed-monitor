# Protects the security boundary: what CI may do, and who may act as CI.

mock_provider "google" {
  mock_resource "google_service_account" {
    defaults = {
      name   = "projects/test-project/serviceAccounts/example@test-project.iam.gserviceaccount.com"
      email  = "example@test-project.iam.gserviceaccount.com"
      member = "serviceAccount:example@test-project.iam.gserviceaccount.com"
    }
  }
}

mock_provider "google" {
  alias = "billing"
}

# Mocked providers can't import, so stand in for the adopted bucket.
override_resource {
  target = google_storage_bucket.state
}

variables {
  project_id           = "test-project"
  state_bucket         = "test-bucket"
  billing_account      = "000000-000000-000000"
  github_repository_id = "123456789"
}

run "ci_cannot_escalate" {
  assert {
    condition     = alltrue([for key, b in google_project_iam_member.ci : endswith(b.role, ".viewer") if startswith(key, "plan:")])
    error_message = "The plan identity must be read-only."
  }

  assert {
    condition = length(setintersection(
      [for b in google_project_iam_member.ci : b.role],
      ["roles/owner", "roles/editor", "roles/resourcemanager.projectIamAdmin", "roles/iam.serviceAccountAdmin", "roles/iam.serviceAccountKeyAdmin", "roles/iam.serviceAccountUser", "roles/iam.serviceAccountTokenCreator"]
    )) == 0
    error_message = "CI must not be able to grant itself more access."
  }
}

run "only_approved_main_deploys_can_apply" {
  assert {
    condition = alltrue([
      for rule in [
        "assertion.repository_id == '123456789'",
        "assertion.ref == 'refs/heads/main'",
        "assertion.environment == 'production'",
      ] : strcontains(google_iam_workload_identity_pool_provider.github["apply"].attribute_condition, rule)
    ])
    error_message = "Apply must require this repository, the main branch and the production environment."
  }
}

run "rejects_a_repository_name" {
  command = plan

  variables {
    github_repository_id = "owner/name"
  }

  expect_failures = [var.github_repository_id]
}
