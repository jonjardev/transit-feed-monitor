# Runbook

Set these before running the commands:

```bash
export PROJECT=your-project REGION=northamerica-northeast1
```

## Feed is stale or unreadable

The alert fires when a feed stays older than the stale limit (5 minutes by default), or when it hasn't been read successfully for 20 minutes.

**1. Look at the recent checks.**

```bash
gcloud logging read 'resource.labels.service_name="feed-checker"' \
  --project "$PROJECT" --freshness 1h --limit 30 \
  --format 'value(timestamp, jsonPayload.event, jsonPayload.feed, jsonPayload.age_seconds, jsonPayload.error, textPayload)'
```

**2. Match what you see.**

| Logs show | Likely cause | What to do |
|---|---|---|
| `feed_checked` with a growing age | STM has stopped updating the feed | Nothing to fix here. Check STM's service notices and wait. |
| `http_400`, `http_401` or `http_403` | The API key is wrong or revoked | Add a new key (below). |
| `http_429` | Over STM's request quota | Run the Scheduler job less often, and raise the 20-minute alert and the 15-minute "unknown" limit to match. |
| `http_5xx`, `timeout` or `connection_error` | STM is having an outage | Wait. The alert closes once checks succeed. |
| `invalid_feed` or `missing_timestamp` | The feed format changed | Compare a fresh response with the GTFS-realtime spec. |
| A Python traceback | The checker or Firestore is failing | Roll back if it began with a deploy. |
| Nothing at all | Scheduler isn't reaching the checker | Go to step 3. |

**3. Test the scheduler.**

```bash
gcloud scheduler jobs describe check-feeds --project "$PROJECT" --location "$REGION"
gcloud scheduler jobs run check-feeds --project "$PROJECT" --location "$REGION"
```

A paused job needs `gcloud scheduler jobs resume`. A permission error means the checker's invoker binding has changed, so re-run the pipeline.

### Replace the API key

The checker reads the key when an instance starts, so deploy again after adding it.

```bash
read -rs STM_KEY && printf %s "$STM_KEY" | gcloud secrets versions add stm-api-key --project "$PROJECT" --data-file=-
```

Then re-run the latest pipeline on `main`, and disable the old secret version once checks succeed.

## API is down

The alert fires when the status page fails from more than one region.

```bash
gcloud run services describe feed-api --project "$PROJECT" --region "$REGION"
gcloud logging read 'resource.labels.service_name="feed-api" AND severity>=ERROR' --project "$PROJECT" --freshness 1h --limit 20
```

`request_failed` in the logs usually means the API can't read Firestore. If the problem began with a deploy, roll back.

## Drift detected

The daily drift workflow fails when GCP and the code on `main` differ. Open the failed run and read its plan.

| The plan shows | What to do |
|---|---|
| A change you merged but haven't deployed | Approve the waiting deploy. |
| A manual change that should go | Re-run the latest pipeline on `main`. The apply restores what the code says. |
| A manual change worth keeping | Add it to the code in a pull request. Once the plan shows no other changes, merge and deploy. |
| A resource to be created that already exists | Someone may have removed it from state. Use an `import` block instead of creating a duplicate. |

If the run failed without showing a plan, the problem is access or configuration, not drift.

## Roll back

Revert the commit on `main` and approve the deploy. This keeps Terraform and the running service in step.
