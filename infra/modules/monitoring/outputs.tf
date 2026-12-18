output "dashboard_id" {
  description = "Resource ID of the dashboard."
  value       = google_monitoring_dashboard.main.id
}

output "stale_after_seconds" {
  description = "Feed age that triggers the alert."
  value       = google_monitoring_alert_policy.feed.conditions[0].condition_threshold[0].threshold_value
}
