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
        # The API drops zeros and empty lists, and fills in the axis. Matching that here
        # keeps the drift check from reporting a change that nobody made.
        for i, chart in local.charts : merge(
          i % 2 == 0 ? {} : { xPos = 24 },
          i < 2 ? {} : { yPos = floor(i / 2) * 16 },
          {
            width  = 24
            height = 16
            widget = {
              title = chart.title
              xyChart = merge({
                dataSets = [{
                  plotType   = chart.plot
                  targetAxis = "Y1"
                  timeSeriesQuery = {
                    timeSeriesFilter = {
                      filter = chart.filter
                      aggregation = merge({
                        alignmentPeriod    = "300s"
                        perSeriesAligner   = chart.aligner
                        crossSeriesReducer = chart.reducer
                      }, length(chart.group_by) == 0 ? {} : { groupByFields = chart.group_by })
                    }
                  }
                }]
              }, chart.threshold == null ? {} : { thresholds = [{ value = chart.threshold }] })
            }
        })
      ]
    }
  })
}
