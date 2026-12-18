# Transit feed monitor

Checks whether Montreal's real-time bus data is up to date, and sends an alert when it isn't. It runs on Google Cloud, and everything except a few one-time setup steps is defined in Terraform.

Transit apps depend on agencies publishing fresh [GTFS-realtime](https://gtfs.org/documentation/realtime/reference/) feeds. A feed can return `200 OK` and still be ten minutes old, so this project measures the age of the data as well as whether the server responds.

## How it works

```mermaid
flowchart LR
  S[Cloud Scheduler<br>every 5 min] -->|signed request| C[Checker<br>private Cloud Run]
  C -->|API key from<br>Secret Manager| STM[STM feeds]
  C --> F[(Firestore)]
  C -->|structured logs| M[Metrics, dashboard<br>and alerts]
  F --> A[API<br>public Cloud Run]
  U[Uptime check] --> A
  U --> M
```

| Path | Contents |
|---|---|
| `app/` | Python service. One image runs as either the API or the checker. |
| `infra/bootstrap/` | Identities, permissions, database, secret and budget. Applied by a person. |
| `infra/live/` | Services, schedule and monitoring. Applied by CI. |
| `infra/modules/` | `service` (a Cloud Run service) and `monitoring`. |
| `scripts/plan-live.sh` | The read-only plan shared by pull requests and the drift check. |
| `docs/runbook.md` | What to do when an alert fires or drift is found. |

## Infrastructure as code practices

| Practice | How it works here | Where |
|---|---|---|
| Changes go through review | Pull requests show a plan. Merges to `main` deploy after approval. | [`pipeline.yml`](.github/workflows/pipeline.yml) |
| Remote state | State is in a versioned, private bucket with locking. Each stack has its own state, so a mistake in one can't damage the other. | [`versions.tf`](infra/live/versions.tf) |
| Drift detection | A daily read-only plan fails if GCP no longer matches the code. | [`drift.yml`](.github/workflows/drift.yml) |
| Reusable modules | Both services use one module. It refuses to give a secret to a public service. | [`modules/service`](infra/modules/service) |
| Tests | Terraform tests cover who can call each service, what CI may do, and input validation. They use a mocked provider, so they need no cloud account. | [`access.tftest.hcl`](infra/bootstrap/tests/access.tftest.hcl) |
| Policy scan | Checkov runs on every change. Exceptions are explained in the code. | [`bootstrap/main.tf`](infra/bootstrap/main.tf) |
| Repeatable builds | Provider versions are locked, actions are pinned to commits, and images are deployed by digest. | [`live/variables.tf`](infra/live/variables.tf) |
| Adopting existing resources | The state bucket must exist before Terraform can run, so it is created once and then imported with an `import` block. | [`bootstrap/main.tf`](infra/bootstrap/main.tf) |
| One source of truth | The stale limit is set once in Terraform and passed to both the app and the alert. | [`live/main.tf`](infra/live/main.tf) |

## Design decisions

**Two services instead of one.** The public API can only read Firestore. The checker holds the STM key, accepts internal traffic only, and can only be called by the scheduler. A flaw in the public service doesn't expose the key.

**Two Terraform stacks.** CI deploys services but can't edit project permissions, because those live in `bootstrap`. The cost is that permission changes need a person to apply them.

**No stored cloud keys.** GitHub Actions uses Workload Identity Federation. Any workflow in the repository can get a read-only identity. Only a job on `main` in the approved `production` environment can get the one that deploys.

**The API key stays out of Terraform state.** Terraform creates the empty secret, and the value is added with `gcloud`.

**Alert on missing data too.** A threshold alert stays quiet if checks stop altogether. A second condition fires when no check has succeeded for 20 minutes, which also covers a broken scheduler, checker or database.

**One environment.** A second one would add duplication without much benefit at this size. Both stacks take the project as a variable, so a staging project would need its own state bucket and variables.

## Known limits

- The plan shown before approval uses the currently deployed image. Terraform plans again during the apply, so changes made in between are not reviewed.
- Drift detection covers the `live` stack only. CI isn't allowed to read the permissions in `bootstrap`, so check that one by running `terraform plan` yourself.
- GitHub pauses scheduled workflows in public repositories after 60 days without activity.
- The mocked tests check the configuration's logic. They can't prove that GCP will accept it.
- A check every 5 minutes can miss a short interruption.
- The budget sends email. It does not stop spending.

## Cost

Designed to stay within or close to the free tiers at low traffic: services scale to zero, instances are capped, and Firestore reads are cached. Google [plans to charge for alerting](https://cloud.google.com/products/observability/pricing) from September 2027 at the earliest, which would come to about US$0.70 a month for this project. Check current prices before you deploy.

## Run the tests

```bash
cd app
python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt
.venv/bin/pytest
```

```bash
for dir in bootstrap live modules/service; do
  terraform -chdir="infra/$dir" init -backend=false
  terraform -chdir="infra/$dir" test
done
```

## Deploy your own

You need Terraform 1.17, the `gcloud` CLI, a GCP project with billing, permission to create budgets, and an API key for STM's GTFS-realtime feeds from the [STM developer portal](https://portail.developpeurs.stm.info/apihub/).

**1. Create the GitHub repository** and note its numeric ID, shown as `id` at `https://api.github.com/repos/OWNER/REPO`.

**2. In the repository settings, create an environment named `production`.** Add yourself as a required reviewer and limit it to the `main` branch. Do this first: GitHub creates missing environments without any protection.

**3. Sign in and create the state bucket.** Bucket names are global, so choose your own.

```bash
export PROJECT=your-project BUCKET=your-project-tfstate REGION=northamerica-northeast1
gcloud auth login
gcloud auth application-default login
gcloud services enable cloudresourcemanager.googleapis.com serviceusage.googleapis.com storage.googleapis.com --project "$PROJECT"
gcloud storage buckets create "gs://$BUCKET" --project "$PROJECT" --location "$REGION" --uniform-bucket-level-access --public-access-prevention
```

**4. Apply the bootstrap stack.** Copy `infra/bootstrap/terraform.tfvars.example` to `terraform.tfvars` in the same folder, fill it in, then run:

```bash
terraform -chdir=infra/bootstrap init -backend-config="bucket=$BUCKET"
terraform -chdir=infra/bootstrap apply
```

**5. Add the STM key.** Paste it when the command waits for input; it won't be shown.

```bash
read -rs STM_KEY && printf %s "$STM_KEY" | gcloud secrets versions add stm-api-key --project "$PROJECT" --data-file=-
```

**6. Configure GitHub Actions.** Add each value from the `github_variables` output as a repository variable, and your email as a repository secret named `ALERT_EMAIL`.

**7. Run the pipeline on `main`** and approve the deploy. If the first run says it can't find a metric, wait 10 minutes and re-run it: new log-based metrics take time to become available to alerts.

To remove everything, run `terraform destroy` in `infra/live`, then in `infra/bootstrap`. The state bucket is protected, so remove that protection or delete the bucket separately.

## Data credit

Transit data belongs to the Société de transport de Montréal (STM) and is used under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). This is an independent project and is not affiliated with STM.
