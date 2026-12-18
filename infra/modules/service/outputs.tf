output "name" {
  description = "Service name."
  value       = google_cloud_run_v2_service.this.name
}

output "uri" {
  description = "Service URL."
  value       = google_cloud_run_v2_service.this.uri
}

output "ingress" {
  description = "Where the service accepts traffic from."
  value       = google_cloud_run_v2_service.this.ingress
}

output "invoker" {
  description = "Who may call the service."
  value       = google_cloud_run_v2_service_iam_member.invoker.member
}

output "env" {
  description = "Plain environment variables set on the container."
  value       = { for e in google_cloud_run_v2_service.this.template[0].containers[0].env : e.name => e.value if e.value != "" }
}
