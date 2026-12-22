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

### What you need

- A Google account and a **GCP project used only for this**, with billing enabled (the next section covers setup). New accounts get free-trial credit.
- **Owner** on the project, and permission to create budgets on its billing account (billing administrator).
- A free API key for STM's GTFS-realtime feeds from the [STM developer portal](https://portail.developpeurs.stm.info/apihub/). Create an account, add the GTFS-realtime APIs to your list, accept the terms and generate a key.
- [Terraform](https://developer.hashicorp.com/terraform/install) 1.17, the [`gcloud` CLI](https://cloud.google.com/sdk/docs/install) and the [`gh` CLI](https://cli.github.com/), or the equivalent in a browser.

### Set up Google Cloud

**1. Create the project.** In the [Cloud console](https://console.cloud.google.com/projectcreate), create a new project and link a billing account. The project ID can't be changed later, and it ends up in service account addresses and the state bucket name. A personal account has no organization, and that is fine. If you do have one, make sure no policy blocks public Cloud Run access (`constraints/iam.allowedPolicyMemberDomains`) or the Montreal region (`constraints/gcp.resourceLocations`).

**2. Sign in twice.** The first sign-in is for `gcloud`, and the second gives Terraform its own credentials.

```bash
gcloud auth login
gcloud auth application-default login
```

**3. Check the project.** Confirm that billing is on, that you are an owner and that Firestore has no database yet. Terraform expects to create the `(default)` database itself.

```bash
export PROJECT=your-project-id REGION=northamerica-northeast1
gcloud projects describe "$PROJECT" --format='value(projectId,lifecycleState)'
gcloud billing projects describe "$PROJECT" --format='value(billingEnabled,billingAccountName)'
gcloud billing accounts list
```

Note the billing account ID, which looks like `012345-6789AB-CDEF01`. Firestore's location can't be changed once the database exists, so choose the region now.

**4. Create the state bucket.** Bucket names are global, so pick your own. Terraform adopts this bucket later and turns on versioning.

```bash
export BUCKET="$PROJECT-tfstate"
gcloud services enable cloudresourcemanager.googleapis.com serviceusage.googleapis.com storage.googleapis.com --project "$PROJECT"
gcloud storage buckets create "gs://$BUCKET" --project "$PROJECT" --location "$REGION" --uniform-bucket-level-access --public-access-prevention
```

**5. Apply the bootstrap stack.** It enables the other APIs and creates the service accounts, the GitHub sign-in setup, the Firestore database, an empty secret, the image registry and a budget alert. Copy `infra/bootstrap/terraform.tfvars.example` to `terraform.tfvars` in the same folder and fill it in. Git ignores that file. You need the numeric ID of your GitHub repository, shown as `id` at `https://api.github.com/repos/OWNER/REPO`. Then read the plan before you apply it.

```bash
terraform -chdir=infra/bootstrap init -backend-config="bucket=$BUCKET"
terraform -chdir=infra/bootstrap plan -out=bootstrap.tfplan
terraform -chdir=infra/bootstrap apply bootstrap.tfplan
```

Then create the empty state for the `live` stack. CI's plan identity is read-only, so it can't do this itself.

```bash
terraform -chdir=infra/live init -backend-config="bucket=$BUCKET"
```

The budget is an email alert and does not stop spending. Applying with the default settings should add nothing to your bill while the project is idle.

**6. Add the STM key.** Paste it when the command waits for input; it won't be shown, and it never enters Terraform state.

```bash
read -rs STM_KEY && printf %s "$STM_KEY" | gcloud secrets versions add stm-api-key --project "$PROJECT" --data-file=-
```

### Set up GitHub

**7. Create the `production` environment first.** Add yourself as a required reviewer and limit it to the `main` branch. GitHub creates missing environments without any protection, so do this before the pipeline holds any cloud settings.

**8. Add the repository variables and secret.** Print the values with `terraform -chdir=infra/bootstrap output github_variables` and add each one as a repository variable. Add the address that should receive alerts as a repository secret named `ALERT_EMAIL`.

Until the variables exist, the plan, deploy and drift jobs skip themselves. Once they exist, each of them needs the secret and a stored STM key.

### Deploy and check

**9. Run the pipeline on `main`** and approve the deploy when it waits for you. It builds the image, applies the `live` stack and calls the API.

**10. Check the result.** Open the URL from `terraform -chdir=infra/live output url`, which is the status page. To run a check without waiting for the schedule:

```bash
gcloud scheduler jobs run check-feeds --project "$PROJECT" --location "$REGION"
```

If the first run says it can't find a metric, wait 10 minutes and re-run it: new log-based metrics take time to become available to alerts. Permission errors on a first deploy usually name the missing role. Fix them in `infra/bootstrap`, which a person applies, and not in `live`.

### Remove everything

Run `terraform destroy` in `infra/live`, then in `infra/bootstrap`. The state bucket is protected, so remove that protection or delete the bucket separately. To remove every resource at once, delete the project. Google keeps a deleted project for 30 days. Revoke the local sign-ins with `gcloud auth revoke` and `gcloud auth application-default revoke`.

## Data credit

Transit data belongs to the Société de transport de Montréal (STM) and is used under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). This is an independent project and is not affiliated with STM.
