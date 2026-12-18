locals {
  api_filter = "resource.type = \"cloud_run_revision\" AND resource.labels.service_name = \"${var.api_service}\""

  charts = [
    {
      title     = "Feed age (seconds)"
      filter    = local.feed_age_filter
      aligner   = "ALIGN_DELTA"
      reducer   = "REDUCE_MEAN"
      group_by  = ["metric.label.feed"]
      plot      = "LINE"
      threshold = var.stale_after_seconds
    },
    {
      title     = "Failed checks by reason"
      filter    = local.feed_failure_filter
      aligner   = "ALIGN_DELTA"
      reducer   = "REDUCE_SUM"
      group_by  = ["metric.label.feed", "metric.label.reason"]
      plot      = "STACKED_BAR"
      threshold = null
    },
    {
      title     = "API requests by response class"
      filter    = "${local.api_filter} AND metric.type = \"run.googleapis.com/request_count\""
      aligner   = "ALIGN_DELTA"
      reducer   = "REDUCE_SUM"
      group_by  = ["metric.label.response_code_class"]
      plot      = "STACKED_BAR"
      threshold = null
    },
    {
      title     = "API latency, 95th percentile (ms)"
      filter    = "${local.api_filter} AND metric.type = \"run.googleapis.com/request_latencies\""
      aligner   = "ALIGN_DELTA"
      reducer   = "REDUCE_PERCENTILE_95"
      group_by  = []
      plot      = "LINE"
      threshold = null
    },
  ]
}

resource "google_monitoring_dashboard" "main" {
  dashboard_json = jsonencode({
    displayName = "Transit feed monitor"
    mosaicLayout = {
      columns = 48
      tiles = [
        for i, chart in local.charts : {
          xPos   = (i % 2) * 24
          yPos   = floor(i / 2) * 16
          width  = 24
          height = 16
          widget = {
            title = chart.title
            xyChart = {
              dataSets = [{
                plotType = chart.plot
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = chart.filter
                    aggregation = {
                      alignmentPeriod    = "300s"
                      perSeriesAligner   = chart.aligner
                      crossSeriesReducer = chart.reducer
                      groupByFields      = chart.group_by
                    }
                  }
                }
              }]
              thresholds = chart.threshold == null ? [] : [{ value = chart.threshold }]
            }
          }
        }
      ]
    }
  })
}
