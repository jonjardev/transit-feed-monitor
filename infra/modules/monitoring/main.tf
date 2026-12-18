locals {
  checker_logs = "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"${var.checker_service}\""

  feed_age_filter     = "resource.type = \"cloud_run_revision\" AND metric.type = \"logging.googleapis.com/user/${google_logging_metric.feed_age.name}\""
  feed_failure_filter = "resource.type = \"cloud_run_revision\" AND metric.type = \"logging.googleapis.com/user/${google_logging_metric.feed_failures.name}\""
}

# --- Metrics, read from the checker's structured logs ---

resource "google_logging_metric" "feed_age" {
  name            = "transit_feed/age"
  description     = "Feed age in seconds, recorded on each successful check."
  filter          = "${local.checker_logs} AND jsonPayload.event=\"feed_checked\""
  value_extractor = "EXTRACT(jsonPayload.age_seconds)"

  label_extractors = {
    feed = "EXTRACT(jsonPayload.feed)"
  }

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "DISTRIBUTION"
    unit        = "s"

    labels {
      key = "feed"
    }
  }

  bucket_options {
    explicit_buckets {
      bounds = [0, 15, 30, 60, 120, 300, 600, 1800, 3600, 86400]
    }
  }
}

resource "google_logging_metric" "feed_failures" {
  name        = "transit_feed/failures"
  description = "Checks that could not read a feed, by feed and reason."
  filter      = "${local.checker_logs} AND jsonPayload.event=\"feed_check_failed\""

  label_extractors = {
    feed   = "EXTRACT(jsonPayload.feed)"
    reason = "EXTRACT(jsonPayload.error)"
  }

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"

    labels {
      key = "feed"
    }
    labels {
      key = "reason"
    }
  }
}

# --- Outside-in check of the public API ---

resource "google_monitoring_uptime_check_config" "api" {
  display_name = "Transit feed API"
  timeout      = "10s"
  period       = "300s"

  http_check {
    path         = "/api/status"
    port         = 443
    use_ssl      = true
    validate_ssl = true
  }

  monitored_resource {
    type = "uptime_url"
    labels = {
      project_id = var.project_id
      host       = trimprefix(var.api_uri, "https://")
    }
  }
}

# --- Alerts ---

resource "google_monitoring_notification_channel" "email" {
  display_name = "Transit feed alerts"
  type         = "email"

  labels = {
    email_address = var.alert_email
  }
}

resource "google_monitoring_alert_policy" "feed" {
  display_name          = "Transit feed is stale or unreadable"
  combiner              = "OR"
  notification_channels = [google_monitoring_notification_channel.email.id]

  conditions {
    display_name = "Feed stayed older than ${var.stale_after_seconds} seconds"

    condition_threshold {
      filter          = local.feed_age_filter
      comparison      = "COMPARISON_GT"
      threshold_value = var.stale_after_seconds
      duration        = "600s"

      aggregations {
        alignment_period     = "300s"
        per_series_aligner   = "ALIGN_DELTA"
        cross_series_reducer = "REDUCE_MEAN"
        group_by_fields      = ["metric.label.feed"]
      }
    }
  }

  # Catches everything the first condition cannot see: STM errors, a revoked
  # key, a broken checker or database, and a scheduler that stopped.
  conditions {
    display_name = "No successful check for 20 minutes"

    condition_absent {
      filter   = local.feed_age_filter
      duration = "1200s"

      aggregations {
        alignment_period     = "300s"
        per_series_aligner   = "ALIGN_DELTA"
        cross_series_reducer = "REDUCE_MEAN"
        group_by_fields      = ["metric.label.feed"]
      }
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = "Runbook: ${var.runbook_url}#feed-is-stale-or-unreadable"
  }
}

resource "google_monitoring_alert_policy" "api_down" {
  display_name          = "Transit feed API is down"
  combiner              = "OR"
  notification_channels = [google_monitoring_notification_channel.email.id]

  conditions {
    display_name = "Uptime check fails from more than one region"

    condition_threshold {
      filter          = "resource.type = \"uptime_url\" AND metric.type = \"monitoring.googleapis.com/uptime_check/check_passed\" AND metric.labels.check_id = \"${google_monitoring_uptime_check_config.api.uptime_check_id}\""
      comparison      = "COMPARISON_GT"
      threshold_value = 1
      duration        = "300s"

      aggregations {
        alignment_period     = "600s"
        per_series_aligner   = "ALIGN_NEXT_OLDER"
        cross_series_reducer = "REDUCE_COUNT_FALSE"
        group_by_fields      = ["resource.label.host"]
      }
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = "Runbook: ${var.runbook_url}#api-is-down"
  }
}
