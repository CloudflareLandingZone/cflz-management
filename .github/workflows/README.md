# Pipelines

Seven workflows, plus one reusable definition the Terraform ones share.

| Workflow                                     | Trigger                                | Touches Cloudflare? | Can change anything? |
| ----------------------------------------------| ----------------------------------------| ---------------------| ----------------------|
| [`ci.yml`](ci.yml)                           | every PR, every push to `main`, manual | no                  | a git tag only: a green push to `main` publishes the next tag (`#major` / `#minor` in a commit message since the last tag, else patch) |
| [`secret-scanning.yml`](secret-scanning.yml) | every PR, every push to `main`, manual | no                  | no                   |
| [`terraform-plan.yml`](terraform-plan.yml)   | manual only                            | reads               | no                   |
| [`drift-detection.yml`](drift-detection.yml) | nightly at 02:17 UTC, manual           | reads               | a GitHub issue only, see [Drift detection](#drift-detection) |
| [`terraform-apply.yml`](terraform-apply.yml) | manual only                            | reads + writes      | yes, after approval  |
| [`state-forget.yml`](state-forget.yml)       | manual only                            | no                  | state only, after approval |
| [`state-unlock.yml`](state-unlock.yml)       | manual only                            | no                  | the state lock only, after approval |
| [`_terraform-run.yml`](_terraform-run.yml)   | called by plan, apply and drift detection | n/a              | n/a                  |

The two `state-*` workflows are maintenance tools with **no automated caller**.
Neither holds a Cloudflare credential, so neither can change anything at
Cloudflare - see their headers.

`state-forget.yml` makes Terraform forget a resource without deleting it, which
is what hands a resource from one layer's state to another's. Kept because the
layer split that created the `dns` layer will not be the last one.

`state-unlock.yml` releases a state lock left behind by a run that was cancelled
while holding it - the `PreconditionFailed` on every subsequent plan for that
account and layer. See ["A cancelled run left the state
locked"](#a-cancelled-run-left-the-state-locked).

## Apply never runs without a plan

`terraform-apply.yml` is started by hand only - it has no `push` trigger, so merging
to `main` never applies anything. When you are ready, run it from the Actions tab.

It plans first, uploads the plan file, waits for a human, then
runs `terraform apply <that plan file>`. There is no `-auto-approve` in this
repository. The reviewer approves a specific plan, and Terraform refuses a saved
plan whose state has moved since, so an apply cannot quietly diverge from what
was reviewed.

There is deliberately **no destroy path**. Destroying a zone takes every DNS
record in it.

## Scopes: platform and environments

Each account tree under `deployment/accounts/` has two levels. The account
folder itself is the **platform** scope: what the account has one of. Each
subfolder (`prod`, `dev`, `test`, any name) is an **environment**: the workloads
of that environment. A layer runs in a scope only if that folder holds its
`<layer>.tfvars`, and every `{account, scope, layer}` run has its own state, its
own plan and its own approval. Every layer used to run for every account, file
or no file; an account upgrading from that needs a `<layer>.tfvars` for each
layer it still has state for. See
[deployment/README.md](../../deployment/README.md#platform-and-environments).

| | Platform | Environment |
|---|---|---|
| Folder | `accounts/<account>/` | `accounts/<account>/<env>/` |
| State key | `<account>/<layer>.tfstate` | `<account>/<env>/<layer>.tfstate` |
| Plan environment | `<account>-plan` | `<account>-<env>-plan` |
| Apply environment | `<account>-<layer>-apply` | `<account>-<env>-<layer>-apply` |
| Dispatch input `environment` | `platform` | `<env>` |

The plan, apply and drift workflows take three inputs, each defaulting to `all`:
`account`, `environment` and `layer`. `environment=dev` runs only what is in the
`dev` folders, with dev's tokens and dev's reviewers, and never reads a prod
file. `environment=platform` runs only the account folders.

Apply one environment at a time. With `environment=all`, every scope shares one
matrix per tier, so a failed or declined dev plan or apply fails that tier and
stops prod and every later tier with it.

A plan run's concurrency group is its ref, account, environment and layer
inputs; an apply run's is its ref, account and environment inputs. So a dev
apply and a prod apply can run side by side, and two applies of the same
selection queue. Each job also holds the per-state-key group described under
[Remote state](#remote-state).

State is isolated per scope when `TF_BACKEND_BUCKET_PREFIX` is set: each scope
has its own bucket and its own R2 keys, held as secrets of that scope's
environments, so a dev job holds nothing that opens prod's state. With
`TF_BACKEND_BUCKET` instead, every scope's state sits in one bucket read with
one pair of repository-level keys: any job, a dev plan included, can read and
overwrite prod's state, and state holds secrets in plain text. Use the first for
any account with more than one scope. See
[A state bucket per scope](#a-state-bucket-per-scope).

In the rest of this document `<account>-plan` and `<account>-<layer>-apply`
name the environments of whichever scope a layer runs in: for a layer in an
environment folder read them as `<account>-<env>-plan` and
`<account>-<env>-<layer>-apply`.

## What gets run, and in what order

Nothing is hardcoded. [`tf-matrix.sh`](../scripts/tf-matrix.sh) and
[`tf-varfiles.sh`](../scripts/tf-varfiles.sh) read the answers out of the
Terraform source, so adding an account, an environment, a layer or a module needs no edit here:

- **Which runs are selected.** A run is an account, a scope and a layer whose
  `<layer>.tfvars` sits in that scope's folder. `terraform-plan.yml` and
  `terraform-apply.yml` are manual, so there is no diff to narrow against: they
  run everything the `account`, `environment` and `layer` inputs allow, which by
  default is the whole fleet. `ci.yml`'s offline plan does narrow by the changed
  files: a change to `accounts/account_a/prod/waf.tfvars` selects the `waf`
  layer for `account_a` / `prod` and nothing else; a change to
  `accounts/account_a/account.tfvars` selects every scope of `account_a`,
  because every environment inherits it; a change to `modules/zone_base/` selects every layer that calls
  that module, wherever it runs.
- **Which var files a layer takes**: a var file belongs to a layer when every
  top-level variable it assigns is declared by that layer. This works because
  no two files in a folder assign the same variable (see
  `deployment/README.md`). The files come from the folder the layer runs in,
  plus the account's `account.tfvars` for an environment. `tf-varfiles.sh`
  fails when two files passed to one layer assign the same variable, and
  `ci.yml`'s `config guards` job runs it for every layer and folder.
- **Platform-only and single-folder layers.** A layer whose `scope.tf` declares
  `deployment_scope = "platform"` owns an account-wide singleton. Its tfvars in
  an environment folder fails `tf-matrix.sh`, and so every workflow that calls
  it. `deployment_scope = "single"` (`bulk_redirects`) may run in any one folder
  of an account; its tfvars in two folders of one account fails the same way.
  Any other value fails too. [`layer-scope.sh`](../scripts/layer-scope.sh) reads
  the file for every workflow and script.
- **Apply order**, as three sequential tiers. Everything within a tier runs
  concurrently; each tier is *planned* only after the previous one has *applied*.

  | Tier | Layers | Why it is here |
  |---|---|---|
  | 1 | `account_governance` | Account-wide permissions and resource-group scope. Every later tier's token is evaluated against what this applies, so it goes out on its own and first. |
  | 2 | `zones`, `ai_gateway`, `bulk_redirects`, `d1`, `device_posture`, `devices`, `gateway`, `lists`, `turnstile`, `wan` | `zones` *creates* zones. The rest touch no zone at all, so nothing waits on them - they ride along in this tier rather than being ordered against each other. `lists` must land before `waf`, `device_posture` before `zerotrust`, whose Access policies name its rules, and `d1` before `workers`, which finds each database it binds by name and needs its migrations applied; all three do by being a tier earlier. |
  | 3 | `certificates`, `dns`, `load_balancing`, `logpush`, `notifications`, `origin_pulls`, `pages`, `r2`, `rules`, `tunnels`, `waf`, `workers`, `zerotrust` | Resolve a zone with `data "cloudflare_zone"`, which fails at plan time until tier 2 has created it. `certificates` is here because every certificate it orders, uploads or issues belongs to a zone, and it reads that zone's plan quota and DNS setup type; `r2` is here because a bucket can be served from a custom domain, even where no bucket currently is; `tunnels` for the same reason, since a tunnel's public hostname needs a CNAME in its zone; `pages` likewise, for the CNAME behind each custom domain; `logpush` because a zone-scoped job is created against its zone, even on an account whose jobs are all account-scoped; `notifications` because a policy can be filtered to a zone, by ID, even where none currently is; `origin_pulls` because Authenticated Origin Pulls is configured on a zone, and only means anything once that zone's SSL mode is `full` or `strict`. `zerotrust` is here by its own `tier.tf` instead: Access applications are addressed by hostname, so they need the zone to exist even though the layer never reads one. |

  Tier 2 and 3 membership is **derived from the Terraform source** - `zone_base`
  call versus `data "cloudflare_zone"` block - so a new layer classifies itself.

  Where that derivation cannot reach, the layer **declares its own tier**, in an
  `apply_tier` local in its own `tier.tf`. Two do. `account_governance` takes
  tier 1 because no Terraform reference expresses "authz must land first" - the
  dependency is on the API's authorisation decision, not on an attribute - and
  `zerotrust` takes tier 3 because it addresses Access applications by hostname
  without ever reading the zone. A declaration wins over the derivation, so keep
  them to cases the source genuinely cannot express, and say why in the file.

  The declaration lives with the layer rather than in a list in
  [`tf-matrix.sh`](../scripts/tf-matrix.sh) so that renaming or retiring a layer
  cannot leave a stale entry behind. It is validated before it is used: the tier
  must be 1 to 3, `apply_tier` set in any file but `tier.tf` is an error rather
  than a silent no-op, and a layer that calls `zone_base` cannot declare itself
  into the tier that waits for zones, which would be waiting for itself.

`ci.yml` asserts all three, so a regression in the derivation fails a PR rather
than silently causing a merged change never to be planned.

## Resource tags

Zones, Access applications, R2 buckets, KV namespaces, D1 databases, queues and
Workers carry
[Cloudflare resource tags](https://developers.cloudflare.com/resource-tagging/) -
`environment`, `team`, and anything else an account wants to filter or report
by. The Cloudflare provider has no tagging resource yet (none as of 5.24.0) and
the Tagging API is in public beta, so tags are written by
[`resource-tags.sh`](../scripts/resource-tags.sh) rather than by Terraform.
Terraform still decides what they are:

1. **`tags.tfvars`**, in the account folder and in each environment folder that
   tags anything, assigns one variable, `resource_tags`: folder-wide defaults, the values a key may take, and per-type defaults and
   per-resource tags keyed by the same logical keys as the other tfvars. Its
   header carries the precedence rules.
2. **Each tagging layer** - `zones`, `zerotrust`, `r2`, `workers`, `d1` - declares that
   variable, validates the shared settings and its own section at plan time
   (unknown resource keys, malformed tag keys, values outside
   `allowed_values`), and outputs the complete tag set of every resource it
   owns, with its ID, as `resource_tags`. See `tags.tf` in each. Every resource
   also carries `managed-by = terraform` and `layer = <layer>`, which tfvars
   cannot override, so a `tag=!managed-by` filter finds what was made by hand.
3. **The apply job** exports that output as an artifact straight after
   `terraform apply`. Only it can read state, and state is the only thing that
   knows the IDs.
4. **The `resource tags` job** in `terraform-apply.yml` runs once per account
   after the last tier, downloads that run's manifests - from the account's
   platform scope and every environment the run applied - and makes Cloudflare
   match them. It reads each resource's tags and writes only the ones that
   differ, so a run with nothing to change writes nothing. It runs in its own
   `<account>-tags-apply` environment: no layer's token needs tag write, and the
   tag token can do nothing but tag. That environment has **no reviewers** - the
   job starts by itself once the Terraform tiers finish. It only writes what an
   apply the reviewers have just approved output, and it has no plan of its own
   to show, so a second approval would add a click and no information. The tag
   diff each resource got is in the job summary. The environment is still
   restricted to `main`, which is what keeps the token off other branches.

A tag change is therefore an ordinary change. Edit `tags.tfvars`, and the apply
re-plans the four layers - the plan shows only `Changes to Outputs` - and the
tags job writes the difference.

- **Cloudflare replaces a resource's whole tag set on every write.** A tag added
  in the dashboard to a resource Terraform manages is removed on the next apply.
  Resources outside the manifests - Workers deployed with wrangler, say - are
  never touched.
- **DNS records are not tagged.** An account can hold thousands, and the beta
  caps an account at 10,000 tags.
- **A layer whose apply failed is not re-tagged in that run**, because it
  uploaded no manifest. The layers that did apply still are, and the next
  successful apply catches the rest up.
- **To tag another layer's resources**, declare `resource_tags` there, add a
  `tags.tf` that outputs the same shape, and add the layer to the `tags.tfvars`
  expectation in `ci.yml`. The workflows find tagging layers by the output, so
  neither needs an edit.
- **When the provider ships a tagging resource**, `for_each` it over the same
  locals in each `tags.tf`, then delete the script, its job and the
  `<account>-tags-apply` environments.

## API rate limiting

Cloudflare allows **1200 API requests per five minutes per credential**. The
`zones` layer holds one `cloudflare_zone`, one `cloudflare_zone_rules` and a
handful of `cloudflare_zone_setting` resources per zone, and every one of them is
a GET on every refresh — so at a few hundred zones a single plan is several
thousand reads. Terraform issues those as fast as its scheduler allows.

The Cloudflare provider used to pace itself: `rps`, `retries`, `min_backoff` and
`max_backoff` were provider arguments in 4.x. The 5.x rewrite dropped all four
and never replaced them, so a 5.x provider has **no rate limiting and no 429
retry at all** ([cloudflare/terraform-provider-cloudflare#5505](https://github.com/cloudflare/terraform-provider-cloudflare/issues/5505)).
Without something in front of it, a large layer fails partway through with

```
429 {"code":971,"message":"Please wait and consider throttling your request speed"}
```

reported as `failed to make http request` against whichever resource was in
flight.

`_terraform-run.yml` therefore starts
[`cf-api-throttle.py`](../scripts/cf-api-throttle.py) after `init` and points the
provider at it with `CLOUDFLARE_BASE_URL`. It is a loopback HTTP listener that
paces every request through a shared token bucket and retries any 429 that still
gets through, honouring the API's own `Retry-After`. 
Terraform sees a slow API rather than a rate-limited one.

Two inputs of `_terraform-run.yml` tune it. Neither is on the Actions dispatch
form: to change one, set it in the `with:` block where `terraform-plan.yml` or
`terraform-apply.yml` calls `_terraform-run.yml`.

| Input | Default | What it does |
|---|---|---|
| `api_rps` | `3.5` | Sustained requests per second. 1200/5min is 4.0/s; 3.5 leaves headroom for anything else using the same token. `0` bypasses the limiter entirely — debugging only. |
| `parallelism` | `4` | Terraform's `-parallelism`. Secondary: it caps concurrent resources, not request rate. It exists so a run whose limiter died degrades gently instead of burning the budget in a minute. |

The consequence is that plans and applies on `zones` are **slow by design**. The
rate limit sets a floor: a refresh of *n* resources cannot finish faster than
`n / api_rps` seconds, whatever the runner does. Raising `api_rps` above 4.0 does
not make it faster, it makes it fail.

Each job's `Stop the rate limiter and report what it absorbed` step publishes what the limiter absorbed —
request count, 429s retried, worst queue wait — to the job summary. **A non-zero
`429s_absorbed` means `api_rps` is too high for that credential**; a warning
about the limiter exiting early means Terraform went unpaced and any 429 in that
log has a different cause.

Four things do *not* go through it, all deliberately: the token check's single
call to `/accounts/<id>/tokens/verify`, which runs before the limiter starts;
`init` (which fetches providers and modules from the registry and GitHub, not
from Cloudflare); the post-apply `kv-bulk-load.sh` (which uses `wrangler`, and
moves 15,000 keys in a handful of bulk calls); and `resource-tags.sh`, which runs
in a job of its own with a token of its own - a separate 1200-request budget - and
paces itself.

The post-apply [`d1-migrations.sh`](../scripts/d1-migrations.sh) *does*: it runs
on the same credential the apply has just spent its budget on, at the worst
moment to be at the front of a 429 backoff, and one request per migration is not
a volume the limiter costs anything. The d1 job sets
`CLOUDFLARE_API_BASE_URL` for that step, which is wrangler's equivalent of the
provider's `CLOUDFLARE_BASE_URL` - while the limiter is running, so `api_rps: 0`
leaves the migrations unpaced too.

Both post-apply steps run only after a successful apply, each after the resource
tag export: the D1 migrations in the `d1` apply job, the KV load in the
`workers` one. `d1` applies in tier 2 and `workers` in tier 3, so the schema is
in place before a Worker that reads it is deployed, and a failed migration stops
the run before tier 3 starts.

### Credential handling

Every proxied request carries the Cloudflare bearer token, so the limiter handles
a live credential. It binds `127.0.0.1` only — nothing off the runner can reach it.

## Remote state

State lives in Cloudflare R2 through Terraform's S3-compatible backend, one state
object per `{account, scope, layer}` run:

```
<state bucket>/
  account_a/gateway.tfstate        platform
  account_a/zerotrust.tfstate
  account_a/prod/zones.tfstate     environment prod
  account_a/prod/waf.tfstate
  account_a/dev/zones.tfstate      environment dev
  ...one key per <layer>.tfvars in the tree
```

The key is derived, not configured: `STATE_KEY` in
[`_terraform-run.yml`](_terraform-run.yml) is `<account>/<layer>.tfstate` for the
platform scope and `<account>/<env>/<layer>.tfstate` for an environment. That
split is the reason a `waf` apply cannot propose destroying a zone - zones are not
in its state - and the reason a dev apply cannot touch prod.

Moving a tfvars file between the account folder and an environment folder
changes its key, and the pipeline does not move state with it. See
[Moving a layer into an environment](../../deployment/README.md#moving-a-layer-into-an-environment).

**Leave the `backend "s3"` block in each layer's `terraform.tf` commented out.**
It is committed as documentation only. `ci.yml` runs `init -backend=false` so
validation needs no R2 credentials, and `_terraform-run.yml` writes the real block
to `backend.generated.tf` at run time, passing bucket, key and endpoint as
`-backend-config` flags so no state location is ever committed. Uncommenting the
block gives two backend blocks and fails the run - the generate step checks for
this and errors with an explanation rather than letting Terraform emit its own
unhelpful message.

Nothing needs pre-creating beyond the bucket itself. The first apply for a run
writes its state object; there is no bootstrap step and no import.

Locking is `use_lockfile = true`, which uses S3 conditional writes - supported by
R2, and needs Terraform 1.11 or newer (every layer requires 1.12, for the
modules' sake - see CONTRIBUTING.md). R2 has no DynamoDB
equivalent, so this plus the per-state-key `concurrency` group is the whole of the
protection against two concurrent applies corrupting one key. Applies,
state-forget and state-unlock share `tf-<account>-<scope>-<layer>`; plans use
`tf-plan-<account>-<scope>-<layer>`, so a queued plan cannot cancel a queued
apply, and rely on the lock (`-lock-timeout=5m`) when they overlap one.

The lock is therefore an object, the state key with `.tflock` appended, sitting next
to the state. A run cancelled before it can delete that object leaves it behind
and blocks the pair - see ["A cancelled run left the state
locked"](#a-cancelled-run-left-the-state-locked).

R2 has no object versioning, so there is no rollback for a state object. Take
periodic copies of the bucket if state loss would be expensive to reconstruct.

Every layer's state holds resource attributes in plain text, including service
token and Turnstile widget secrets Cloudflare returns, the identity provider,
device posture, Logpush, Pages and WAN secrets the plan sent, origin pull private
keys, and complete WAF expressions. The bucket is a secret store: no public
access, no public bucket URL, no custom domain, and the R2 token below scoped to
it alone.

### A state bucket per scope

Which bucket a run uses depends on which of two repository variables is set.
Setting both, or neither, fails the run.

| | `TF_BACKEND_BUCKET_PREFIX` (recommended) | `TF_BACKEND_BUCKET` |
|---|---|---|
| Buckets | One per scope: `<prefix>-<account>-<scope>`, where scope is `platform` or the environment folder, and underscores become hyphens (`yourorg-tfstate-account-a-prod`) | One, shared by every account and scope |
| R2 keys | One pair per scope, each able to read and write that scope's bucket only. Environment secrets, in the scope's plan environment and each of its apply environments | One pair, repository secrets, able to read and write everything |
| What a `dev` job can reach | `dev`'s state | Every scope's state, `prod`'s and the platform's included |
| Set up by | [`bootstrap-state-backend.sh`](../scripts/bootstrap-state-backend.sh) | By hand |

The state key is the same in both (`account_a/prod/zones.tfstate`), so the tree
above describes each bucket: a per-scope bucket simply holds one scope's part
of it.

The per-scope bucket name is derived by
[`tf-state-bucket.sh`](../scripts/tf-state-bucket.sh) from the account and scope
of the run, and is not a setting. An environment-level variable could be set in
the wrong environment, or be missing from one and fall back to a repository
value, and the job would then read another scope's bucket with no error. A
derived name cannot be set wrongly, and a job holding the wrong keys gets a 403
from R2.

The keys are the part that can still go wrong, so two things are checked:

- Every plan, apply, drift, state-forget and state-unlock run starts with
  `tf-state-bucket.sh check` in a job that has no environment. The only
  `R2_ACCESS_KEY_ID` such a job can see is a repository- or organisation-level
  one, and with `TF_BACKEND_BUCKET_PREFIX` set its presence fails the run. A
  repository-level key would otherwise stand in for any environment that is
  missing its own. The same check fails two scopes whose folder names make the
  same bucket name, and it warns on every run while more than one scope shares
  a bucket.
- `bootstrap-environments.sh` refuses to run in the same situation.

**What this isolates, and what it does not.** It separates jobs and
credentials: a dev run, a leaked dev key or a mistake in a dev workflow cannot
read or overwrite prod's state. It does not make repository write access a
boundary between people. A plan environment has no reviewers and accepts any
branch, because plans run from feature branches, so anyone who can push a branch
can run a workflow in `<account>-prod-plan` and use the R2 keys and the
read-only token it holds. Where that matters, limit the prod plan environment's
deployment branches to `main`, so prod plans run from `main` only, or keep prod
in a repository of its own. Apply environments are already `main`-only and
gated.

The plan environment's key can write as well as read. A plan takes the state
lock, which is an object in the bucket.

**Setting it up on a new repository.** Create the environments first (the plan
environments by hand, the rest with `bootstrap-environments.sh`), then:

```bash
gh variable set TF_BACKEND_ENDPOINT --repo <owner/repo> --body "https://<state-account-id>.r2.cloudflarestorage.com"
gh variable set TF_BACKEND_BUCKET_PREFIX --repo <owner/repo> --body "yourorg-tfstate"
DRY_RUN=1 bash .github/scripts/bootstrap-state-backend.sh   # lists the buckets and environments
bash .github/scripts/bootstrap-state-backend.sh
```

For each scope the script creates the bucket, creates an account-owned API
token with `Workers R2 Storage Bucket Item Write` on that bucket alone, and sets
the token's S3 credentials as `R2_ACCESS_KEY_ID` and `R2_SECRET_ACCESS_KEY` in
the scope's environments. The values go from the Cloudflare API to GitHub
without being printed or written to disk. It prompts for a Cloudflare API token
on the state account with `Account API Tokens:Edit` and
`Workers R2 Storage:Edit`; delete that token afterwards.

It only sets secrets in environments that already exist, and lists the ones it
could not find. A secret cannot be read back, so when a scope gains an
environment later (a new layer's apply environment), re-run it with `ROTATE=1`
and `ONLY_ACCOUNT` / `ONLY_SCOPE`: the scope's keys are rolled and set again in
all of its environments. The same command rotates a key that may have leaked.
Runs in flight on that scope lose access to state when its keys are rolled, so
rotate between runs.

#### Moving to a state bucket per scope

For a repository already running on one shared bucket. Nothing is planned
against empty state at any point: between steps 2 and 4 runs fail, because each
environment's new key cannot open the shared bucket.

1. Check nothing is running and no `.tflock` object is in the bucket. Disable
   the Drift Detection workflow for the duration.
2. Run `bootstrap-state-backend.sh` with the prefix in the environment, and
   leave the repository variables alone for now:

   ```bash
   TF_BACKEND_BUCKET_PREFIX=yourorg-tfstate bash .github/scripts/bootstrap-state-backend.sh
   ```

3. Copy each scope's state into its bucket, keeping the key. Use an S3 client
   and an R2 key of your own that can read the old bucket and write the new
   ones, and delete that key afterwards. Copy `.tfstate` objects only.

   ```bash
   export AWS_ACCESS_KEY_ID=<your key> AWS_SECRET_ACCESS_KEY=<its secret> AWS_DEFAULT_REGION=auto
   # R2 does not accept the checksums newer AWS CLI versions send by default.
   export AWS_REQUEST_CHECKSUM_CALCULATION=when_required AWS_RESPONSE_CHECKSUM_VALIDATION=when_required
   EP=https://<state-account-id>.r2.cloudflarestorage.com
   OLD=yourorg-cloudflare-platform-tfstate

   # Platform scope: the objects directly under <account>/, not its subfolders.
   aws s3 cp "s3://$OLD/account_a/" "s3://yourorg-tfstate-account-a-platform/account_a/" \
     --recursive --endpoint-url "$EP" --exclude '*' --include '*.tfstate' --exclude '*/*'

   # One environment.
   aws s3 cp "s3://$OLD/account_a/prod/" "s3://yourorg-tfstate-account-a-prod/account_a/prod/" \
     --recursive --endpoint-url "$EP" --exclude '*' --include '*.tfstate'
   ```

4. Switch the pipeline over and remove the shared credentials:

   ```bash
   gh variable set TF_BACKEND_BUCKET_PREFIX --repo <owner/repo> --body "yourorg-tfstate"
   gh variable delete TF_BACKEND_BUCKET --repo <owner/repo>
   gh secret delete R2_ACCESS_KEY_ID --repo <owner/repo>
   gh secret delete R2_SECRET_ACCESS_KEY --repo <owner/repo>
   ```

5. Run Terraform Plan with every input at `all`. Every run must report no
   changes. A run that proposes creating everything is reading an empty bucket:
   apply nothing, and check step 3 for that scope.
6. Re-enable Drift Detection. Once a few runs have passed, delete the old
   bucket and revoke the R2 token that the repository-level keys came from. Its
   keys were readable by every job for as long as they existed, so revoking the
   token matters more than deleting the secrets did.

[Moving a layer into an environment](../../deployment/README.md#moving-a-layer-into-an-environment)
is a copy between two buckets in this layout, done the same way as step 3.

## Required configuration

### Repository variables

| Name                  | Example                                               | Notes                                                        |
| -----------------------| -------------------------------------------------------| --------------------------------------------------------------|
| `TF_BACKEND_BUCKET_PREFIX` | `yourorg-tfstate`                                | Name prefix of the per-scope state buckets, see [A state bucket per scope](#a-state-bucket-per-scope). Set this or `TF_BACKEND_BUCKET`, never both. |
| `TF_BACKEND_BUCKET`   | `yourorg-cloudflare-platform-tfstate`                 | One R2 bucket holding every scope's state. Only for an account tree with a single scope. |
| `TF_BACKEND_ENDPOINT` | `https://<state-account-id>.r2.cloudflarestorage.com` | S3-compatible R2 endpoint.                                   |
| `MODULES_APP_ID`      | `1234567`                                             | App ID of the modules-reader GitHub App below. Not a secret. Only for private module forks. |

### Repository secrets

| Name                      | Notes                                                                            |
| ---------------------------| ----------------------------------------------------------------------------------|
| `R2_ACCESS_KEY_ID`        | **Only with `TF_BACKEND_BUCKET`.** R2 API token, Object Read & Write on the shared bucket only. It reaches every scope's state. With `TF_BACKEND_BUCKET_PREFIX` this must not exist at repository level: each scope's environments hold their own, set by `bootstrap-state-backend.sh`, and a run fails while a repository-level one is present. |
| `R2_SECRET_ACCESS_KEY`    | Its secret. Same rule.                                                           |
| `MODULES_APP_PRIVATE_KEY` | The modules-reader App's private key, PEM including the header and footer lines. Only for private module forks. |

### Reading the private modules repository

Not needed by default. Every layer sources its modules from the public
Terraform Registry and `modules-auth`'s `repository` default is `''`, so the
action skips itself and the App, `MODULES_APP_ID` and `MODULES_APP_PRIVATE_KEY`
do not have to exist. The rest of this section applies only if you point the
layers at private forks of the `terraform-cloudflare-lz-<module>` repositories.
`GITHUB_TOKEN` is scoped to this repository alone, so `terraform init` cannot
clone a private module and fails with `could not read Username for 'https://github.com'`.

[`../actions/modules-auth`](../actions/modules-auth/action.yml) fixes that: it
mints a GitHub App installation token per run and rewrites `https://github.com/`
in the runner's git config to carry it. It runs in every job that inits -
`_terraform-run.yml`, `state-forget.yml`, `state-unlock.yml`, and `validate`
and `offline-plan` in `ci.yml` - and none of them check for the App settings
themselves, so with Registry sources they run without them.

To create the App, once, at organisation level:

1. **Org settings → Developer settings → GitHub Apps → New GitHub App.** Name it
   something like `cf-terraform-modules-reader`. Untick Webhook → Active.
2. **Repository permissions: Contents → Read-only.** Nothing else. It needs no
   account permissions and no write anywhere.
3. Generate a private key, put the PEM in `MODULES_APP_PRIVATE_KEY`, and the App
   ID in `MODULES_APP_ID`.
4. **Install the App on the module repositories only** - "Only select
   repositories", one per private module fork. Set the `repository` input's
   default in [`modules-auth`](../actions/modules-auth/action.yml) to their
   names, comma-separated (no call site sets it, so the default is what every
   job uses). [`modules-auth`](../actions/modules-auth/action.yml) mints its
   token for exactly those repositories, so an org-wide install buys nothing -
   and it would let anyone holding the private key mint a token for every
   repository in the org.

A token is minted fresh per job, expires within the hour, and is revoked by the
action's post step. Nothing is tied to an individual, so nobody leaving breaks
the pipeline, and there is no PAT expiry to diarise.

An App token is preferred over a fine-grained PAT precisely because of step 4:
the PAT equivalent would be long-lived, owned by a person, and only as narrow as
whoever last edited it remembered to make it.

### Environments

Per scope: **one plan environment and one apply environment per layer that runs
there**, plus one **`<account>-tags-apply`** per account for the
[resource tags](#resource-tags) job. The platform scope uses `<account>-plan`
and `<account>-<layer>-apply`; an environment folder uses `<account>-<env>-plan`
and `<account>-<env>-<layer>-apply`. Create the plan environments by hand;
[`bootstrap-environments.sh`](../scripts/bootstrap-environments.sh) creates the
rest with a `main`-only branch policy: an apply environment with its reviewer
gate for every `<layer>.tfvars` in the tree, and `<account>-tags-apply` without
one. `ONLY_SCOPE=dev` limits it to one environment, which is how dev gets
different reviewers from prod. It refuses to run while a platform-only layer's
tfvars sits in an environment folder, a single-folder layer's tfvars sits in two
folders of one account, or while a repository-level
`CLOUDFLARE_API_TOKEN` exists (that would hide a token-less environment from the
state-forget/unlock check).

Separate environments per scope are what keep dev and prod apart: different
reviewers, different tokens, different `TF_VAR_` secrets, and with
`TF_BACKEND_BUCKET_PREFIX` different state buckets and R2 keys
([`bootstrap-state-backend.sh`](../scripts/bootstrap-state-backend.sh) sets
those, in the plan environment and every apply environment of the scope). The table below shows
the platform names for `account_a`. A layer in `account_a/prod/` uses the same
token scope in `account_a-prod-<layer>-apply`, with a token of its own
(`TOKEN_ENVIRONMENT=prod` with `bootstrap-account-tokens.sh`; add
`TOKEN_ACCOUNT=account_a` to mint only the tokens that folder's layers use).
[VARIABLES_AND_SECRETS.md](../../VARIABLES_AND_SECRETS.md) lists every value each
one needs.

| Environment                          | Reviewers    | `CLOUDFLARE_API_TOKEN` scope                                                                                                                                                                                                    |
| --------------------------------------| --------------| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `account_a-plan`                     | none         | read-only: every `Read` permission group, at account and zone scope - how `bootstrap-account-tokens.sh` builds `terraform-plan`. A hand-built token needs Read on every product any layer manages, and on each new one a layer adds. That includes groups whose reads are sensitive in their own right - `AI Gateway:Read` returns logged prompts, `Zero Trust: PII Read` the personal data in Zero Trust logs - and this environment has no reviewer |
| `account_a-zones-apply`              | **required** | `Zone:Edit`, `DNS:Edit`, `Zone Settings:Edit`; plus `Bot Management:Edit` where bot management is configured. A run that manages rate plans also needs `Billing:Read` and `Billing:Write` - on a separate token for that run, never the routine one |
| `account_a-waf-apply`                | **required** | `Zone WAF:Edit`, `Zone:Read`, notably *not* `Zone:Edit`. Not documented in the layer's `providers.tf`, which is a bare provider block                                                                                          |
| `account_a-load_balancing-apply`     | **required** | `Account Load Balancers:Edit`, `Zone Load Balancers:Edit`, `Zone:Read`                                                                                                                                                          |
| `account_a-r2-apply`                 | **required** | `Workers R2 Storage:Edit` at account scope; plus `Zone:Read` and `Zone DNS:Edit` only if a bucket has a custom domain                                                                                                           |
| `account_a-account_governance-apply` | **required** | `Account Settings:Edit`, and nothing at zone scope                                                                                                                                                                              |
| `account_a-zerotrust-apply`          | **required** | `Access: Organizations, Identity Providers, and Groups:Edit`, `Access: Apps and Policies:Edit`, `Access: Service Tokens:Edit`, all at account scope                                                                             |
| `account_a-device_posture-apply`     | **required** | `Zero Trust:Edit` at account scope, and nothing else. The same grant as `gateway`: Cloudflare has no narrower permission group for posture rules and service provider integrations |
| `account_a-devices-apply`            | **required** | `Zero Trust:Edit` at account scope, and nothing else. The same grant again: Cloudflare has no narrower permission group for device settings and device profiles |
| `account_a-tunnels-apply`            | **required** | `Cloudflare Tunnel:Edit` at account scope; plus `Zone:Read` and `DNS:Edit` only if an ingress rule names a `zone_key`, for its proxied CNAME                                                                     |
| `account_a-logpush-apply`            | **required** | `Logs:Edit` at account and zone scope, and `Zone:Read`; plus `Zero Trust: PII Read` at account scope only if a job pushes an Access, Gateway or DEX dataset |
| `account_a-notifications-apply`      | **required** | `Notifications:Edit` at account scope (the API refers to the same grant as Notifications Write); plus `Zone:Read` only if a policy names a `zone_key`. Changes no traffic, but can repoint any alert at a destination of its choosing, or switch the alert a SOC relies on off |
| `account_a-origin_pulls-apply`       | **required** | `SSL and Certificates:Edit` and `Zone:Read` at zone scope, and nothing at account scope. Notably *not* `Zone:Edit` and *not* `DNS:Edit` |
| `account_a-certificates-apply`       | **required** | `SSL and Certificates:Edit` and `Zone:Read` at zone scope, and nothing at account scope - the same grant as `origin_pulls`. Notably *not* `Zone:Edit` and *not* `DNS:Edit`. Can disable Universal SSL, delete any edge certificate and revoke any Origin CA certificate on the zones it covers |
| `account_a-gateway-apply`            | **required** | `Zero Trust:Edit` at account scope, and nothing else. The API refers to the same grant as Zero Trust Write; it covers both the Gateway policy APIs and the category and application catalogues the layer resolves names against |
| `account_a-wan-apply`                | **required** | `Magic Transit:Edit` at account scope, and nothing else. The permission group is named after the older product and covers the Cloudflare WAN tunnel and route APIs                                                              |
| `account_a-bulk_redirects-apply`     | **required** | `Account Filter Lists:Edit`, `Account Rulesets:Edit` at account scope, and nothing at zone scope. Can redirect any hostname the account serves |
| `account_a-dns-apply`                | **required** | `DNS:Edit`, `Zone:Read` |
| `account_a-lists-apply`              | **required** | `Account Filter Lists:Edit` at account scope. Not documented in the layer's `providers.tf`, which is a bare provider block |
| `account_a-turnstile-apply`          | **required** | `Turnstile:Edit` at account scope, and nothing else - the API refers to the same grant as Turnstile Sites Write. The narrowest apply token here, but not a low-value one: reading a widget returns its secret key |
| `account_a-ai_gateway-apply`         | **required** | `AI Gateway:Edit` at account scope, and nothing else - the API refers to the same grant as AI Gateway Write. Not `AI Gateway Run`: the pipeline never sends traffic through a gateway. Not a low-value token either - it can read and delete every gateway's logs, which are prompts and responses, and so can the plan token's `AI Gateway:Read` |
| `account_a-pages-apply`              | **required** | `Cloudflare Pages:Edit` at account scope; `Zone:Read` and `DNS:Edit` at zone scope only where a custom domain names a `zone_key`, for its CNAME. Nothing in Zero Trust - Access for a project is written by the `zerotrust` token. Wider than it reads: it can repoint a production site's Git source or Direct Upload any build to it |
| `account_a-rules-apply`              | **required** | Edit on the zone-level cache, late transform, origin, dynamic redirect and config settings ruleset phases, and `Zone:Read` - one permission group per phase, listed in the layer's `providers.tf`. Origin rules need **Zone > Origin Rules > Edit** specifically. Without it, creating a zone's first `http_request_origin` ruleset fails with `403 request is not authorized`, while cache rules in the same apply still succeed. Single Redirects need **Zone > Single Redirect > Edit** (the API calls it Dynamic URL Redirects Write), which can redirect any URL on the zones the token covers. Configuration Rules need **Zone > Config Rules > Edit** (the API calls it Config Settings Write), which can lower the SSL mode for any hostname on the zones the token covers, without `Zone Settings:Edit` |
| `account_a-workers-apply`            | **required** | `Workers Scripts:Edit`, `Workers KV Storage:Edit` at account scope, and `Zone:Read`; plus `Queues:Edit` where the layer declares queues, `D1:Read` where a Worker binds a D1 database (to resolve its key by name), `Workers Routes:Edit` only if a Worker declares routes, and `DNS:Edit` only for a custom domain |
| `account_a-d1-apply`                 | **required** | `D1:Edit` at account scope, and nothing else. The widest grant its size suggests: it carries query execution over the D1 REST API, which is what the post-apply migrations step uses and also what lets the token read or rewrite any database in the account |
| `account_a-tags-apply`               | none         | Resource Tagging write at account scope, plus zone scope for zone tags, and nothing else. Used by the `resource tags` job, not by a layer. The groups are in beta and not in Cloudflare's published list, so `bootstrap-account-tokens.sh` finds them by name - and never takes `Access: Tags`, a different feature |

…and the same for `account_b` and for each environment folder. Each token is scoped to **one account and one
layer**, and each scope holds its own: the scopes are the ones documented in each layer's `providers.tf` where it carries them, and
splitting them is the reason the layers were split in the first place. A WAF
token cannot delete a zone.

`state-forget.yml` and `state-unlock.yml` take the same `account`,
`environment` and `layer` inputs (`environment` defaults to `platform`, and an
empty value means `platform` too) and run in that scope's apply environment for
the layer, purely to borrow its reviewer gate. A secret-less `check` job runs
first and refuses the run before any environment is entered unless `confirm`
equals the layer, the account and layer exist, and `environment` is `platform`
or an existing environment folder (never `all`). It also refuses a platform-only
layer in an environment. The job itself then refuses to touch state if the apply environment
holds no `CLOUDFLARE_API_TOKEN`: GitHub creates a missing environment on first
use with no reviewers, and that must not be enough to run `state rm` or release
a lock. They check only that the token is set and never put it in a step's
environment, so adding a layer needs no new environment for them.

Every run checks the token's shape before `terraform init` - see "Check the API
token is a well-formed bearer credential" in
[`_terraform-run.yml`](_terraform-run.yml). Whitespace in the value, or a global
API key (`cfk_`) where a token belongs, fails the job immediately; anything else
is a warning and the run continues. This exists because Cloudflare answers a
malformed `Authorization` header with 6003/6111 "Invalid format for
Authorization header" - a header parse error thrown before the token is looked
up, so it looks nothing like a credential problem and no amount of scope fixes
it. Terraform reports it per-resource as "failed to make http request", which on
a large layer means waiting out most of a plan for an answer that had nothing to
do with the layer. Set the secret by piping the value in, never by pasting it as
an argument, and re-copy from the token's own reveal view rather than from
anywhere it may have been line-wrapped.

`Workers R2 Storage:Edit` is a control-plane permission: it creates, configures and deletes buckets, but it
cannot read or write a single object. Object access goes through an R2 access
key, which is a separate S3 credential that this repository deliberately never
creates or holds - see [../../deployment/README.md](../../deployment/README.md).
The exception is `R2_ACCESS_KEY_ID`, the state backend's key, which is scoped
to one state bucket alone.

The `account_governance` token deserves separate thought. `Account Settings:Edit`
is what invites members and creates user groups, which makes it the only token in
the set that can grant somebody else access to the Cloudflare account. It holds
nothing at zone scope in exchange, so it cannot touch DNS or a firewall rule, but
treat its reviewer list as the tightest of the set.

The `gateway` token needs the same care. `Zero Trust:Edit` can rewrite the egress filter
in either direction: it can block what people reach, and - the one that matters -
it can add a Do Not Inspect policy, which stops a channel being decrypted, logged
in detail or matched by a DLP profile. That change looks like one more rule in a
plan and is the difference between data exfiltration being visible and not, so
read this layer's diffs for what they stop watching as much as for what they
stop. The token holds nothing at zone scope and cannot reach Access.

The `zerotrust` token needs it as well. `Access: Organizations,
Identity Providers, and Groups:Edit` can change the team name, add a login method
and rewrite every Access group, which is enough to reach everything sitting
behind Access - the internal systems rather than the Cloudflare dashboard. Give
it the same reviewer list as `account_governance`.

The `tunnels` token is its counterpart, and deliberately a separate one.
`Cloudflare Tunnel:Edit` decides what is reachable at all: it can publish any
internal service on a public hostname, route any private range to any connector,
and - because the connector token endpoint accepts the same permission - fetch
the token that runs any tunnel on the account. It holds nothing from the Access
permission groups, so it cannot decide who gets in, and the `zerotrust` token in
turn cannot touch a tunnel. Between them they are the whole of what sits behind
Cloudflare One, so give both the same reviewer list. The layer never sends a
tunnel secret or reads a connector token, so its environment carries no
`TF_VAR_` secret and its state holds no credential that can run a connector.

The `logpush` token decides where logs go. `Logs:Edit` can point any dataset -
every request to every zone, every DNS query a Gateway user made - at any
destination it can name, and it can switch off the job a SOC depends on:
exfiltration and blinding in one grant. Jobs on Access, Gateway and DEX datasets
also need `Zero Trust: PII Read`, without which Cloudflare will not create,
change or delete them. It changes no traffic, but give it the same reviewer list
as `gateway` and `zerotrust`.

The `origin_pulls` token holds `SSL and Certificates:Edit` at zone scope, which
is what uploads a client certificate and switches Authenticated Origin Pulls on.
It is deliberately not given `Zone:Edit` or `DNS:Edit`. Either grant on its own
is survivable; together with this one they are not, because a holder who can
both repoint a hostname and decide which certificate the edge presents can stand
up an origin of their own and have Cloudflare authenticate to it. Give it the
same reviewer list as `zones`, and remember the private keys live in its state
rather than in its token - see the layer secret below.

The `certificates` token is the same grant again, because Cloudflare has no
narrower permission group for edge certificates, Total TLS or Origin CA. So
either token can do the other's job; the split buys a separate environment and
reviewer list, not a smaller blast radius. What this one can do is take a site
off TLS: switch Universal SSL off, delete the certificate pack or custom
certificate a hostname depends on, or revoke the Origin CA certificate an origin
is serving, each of which fails visitors' or the edge's handshakes at once. It
is not given `Zone:Edit` or `DNS:Edit`, for the reason given for `origin_pulls`.
Give it the same reviewer list as `zones`.

The `devices` token is the same grant a third time, and for the same reason the
layer is its own: review. A device profile decides what traffic reaches Gateway at
all. One split tunnel exclusion, or the Gateway proxy switched off in device
settings, takes traffic out of every DNS, network and HTTP policy without a line
changing in the `gateway` plan - and a bad include list can take a fleet off the
network. Give it the same reviewer list as `gateway`.

The `device_posture` token holds `Zero Trust:Edit`, the same grant as `gateway`,
because Cloudflare offers nothing narrower for posture. So the split this layer
buys is of state and review, not of API scope: that token could edit a Gateway
policy too. What it decides is quieter than it looks. Every Access and Gateway
policy that requires a check trusts this layer's definition of passing, so
loosening a check - a lower OS version, an EDR score threshold dropped, a
signing thumbprint removed - admits more devices everywhere the check is named,
without a single policy diff. Give it the same reviewer list as `zerotrust` and
`gateway`.

The `zerotrust` layer takes one secret: **`TF_VAR_IDENTITY_PROVIDER_SECRETS`**,
a JSON object of OAuth client secrets keyed the same way as the
`identity_providers` map, exported as `TF_VAR_identity_provider_secrets` for
`zerotrust` runs only; no other layer's plan sees it. It belongs in the **`<account>-plan`** environment, not `zerotrust`'s apply
one: the plan step is what reads it, and apply runs the saved plan without
re-reading `TF_VAR_`.

```
TF_VAR_IDENTITY_PROVIDER_SECRETS = {"entra_id":"<Entra app registration client secret>"}
```

It is a GitHub Environment secret rather than a repository secret, so it is
scoped to the one account it belongs to, and it never appears in a `.tfvars`
file. It does reach Terraform state in plain text - Cloudflare stores it and
Terraform records what it sent - which is why this layer's state and its plan
files are treated as credential material. See
[../../deployment/README.md](../../deployment/README.md).

Unlike the other layer secrets below, it is exported on **every** plan, set or
not. An unset secret reaches Terraform as an empty string, which is not a valid
map, so a `zerotrust` plan without `TF_VAR_IDENTITY_PROVIDER_SECRETS` fails with
`Missing expression`. On an account that declares no OAuth-type identity
provider, set it to `{}`. Every OAuth-type provider (`azureAD`, `oidc`, `okta`,
`google` and the like) needs its secret in it, or the plan fails; SAML and the
one-time PIN need none.

The `wan` layer takes secrets on the same terms, and for the same reasons.
**`TF_VAR_WAN_IPSEC_TUNNEL_PSKS`** is a JSON object of IPsec pre-shared
keys keyed the same way as the `wan_ipsec_tunnels` map, exported as
`TF_VAR_wan_ipsec_tunnel_psks` for the run, and
**`TF_VAR_WAN_BGP_MD5_KEYS`** does the same for BGP session keys where any tunnel
peers.

```
TF_VAR_WAN_IPSEC_TUNNEL_PSKS = {"london_primary":"<psk>","london_secondary":"<psk>"}
```

A PSK is the whole of a tunnel's authentication, and the tunnel endpoints it
pairs with are in the same state file, so treat a leak of `wan` state as a
network compromise: rotate every key in it, at both ends. One key per tunnel,
32 or more random characters, never reused between tunnels or sites.

`TF_VAR_WAN_BGP_MD5_KEYS` is credential-shaped and belongs in an environment
secret for that reason alone. It is not a security control - Cloudflare's own
documentation says MD5 is not a valid security mechanism and the key is not
treated as a secret. It stops accidental peering, not an attacker.

Both are wired into [`_terraform-run.yml`](_terraform-run.yml) for the `wan`
layer only, and only when set: exported unconditionally, an unset secret would
hand Terraform an empty string where it expects a map and fail every `wan` plan
without one. Hold them in **`<account>-plan`**, for the same reason as the
`zerotrust` one. Leaving both unset is valid: each IPsec tunnel then gets a PSK
Cloudflare generates, visible only in the dashboard, and BGP sessions peer
without an MD5 key.

The `logpush` layer takes two secrets, and those are wired in:
[`_terraform-run.yml`](_terraform-run.yml) exports them for the `logpush` layer
only, and only when set - the conditional export described above - so an unset
secret never reaches Terraform as an empty string. They belong in the
**`<account>-plan`** environment, because the plan step is what reads them and
apply runs the saved plan without re-reading `TF_VAR_`:

```
TF_VAR_LOGPUSH_DESTINATION_SECRETS  = {"audit_archive":"r2://<bucket>/audit/{DATE}?account-id=<id>&access-key-id=<key id>&secret-access-key=<secret>"}
TF_VAR_LOGPUSH_OWNERSHIP_CHALLENGES = {"primary_http_requests":"<challenge token>"}
```

The first is the whole destination URI, keyed by job, for any job whose
destination carries a credential - R2 keys, a Splunk HEC token, a Datadog API
key, an Azure SAS. The second is the ownership challenge token for destinations
that ask for one. Both land in the saved plan and in `logpush` state in plain
text. The plan environment has no reviewer gate, so anyone who can dispatch a
plan can reach them - the same trade `TF_VAR_IDENTITY_PROVIDER_SECRETS` makes.
Scope each destination credential to the one bucket or index it writes to.

The `device_posture` layer takes one secret, wired in the same way and for the
same reason held in the **`<account>-plan`** environment:
**`TF_VAR_DEVICE_POSTURE_INTEGRATION_SECRETS`**, a JSON object of service
provider credentials keyed like the `device_posture_integrations` map.

```
TF_VAR_DEVICE_POSTURE_INTEGRATION_SECRETS = {"intune":{"client_secret":"<Entra app registration client secret>"}}
```

Most types take `client_secret`; Uptycs takes `client_key` and `client_secret`,
and a custom integration `access_client_secret`. Each one reads device inventory
out of an MDM or EDR, lands in the saved plan and in `device_posture` state in
plain text, and should be scoped read-only at the provider with an expiry.

The `origin_pulls` layer takes one secret, wired in the same way and held in the
**`<account>-plan`** environment for the same reason:
**`TF_VAR_ORIGIN_PULL_CERTIFICATES`**, a JSON object of client certificates and
their private keys, keyed by the `certificate_key` the account tree refers to.

```
TF_VAR_ORIGIN_PULL_CERTIFICATES = {"api_origin":{"certificate":"-----BEGIN CERTIFICATE-----\n...","private_key":"-----BEGIN PRIVATE KEY-----\n..."}}
```

Only needed where a zone uploads a certificate of its own; one running on the
certificate Cloudflare presents by default needs nothing here. PEM is
line-structured and a value flattened to one line is rejected by Cloudflare, so
build it with `jq -n --rawfile cert x.crt --rawfile key x.key
'{<certificate_key>: {certificate: $cert, private_key: $key}}'` rather than
pasting. Each private key is an identity the origin has been told to trust, and
it lands in the saved plan and in `origin_pulls` state in plain text - so a leak
of either is a leak of the certificate, and the fix is to upload a replacement
and only then drop the old one from the origin's trust store.

The `certificates` layer takes one secret, wired in the same way and held in
the **`<account>-plan`** environment for the same reason:
**`TF_VAR_CUSTOM_CERTIFICATES`**, a JSON object of custom edge certificates and
their private keys, keyed by the `certificate_key` the account tree refers to.

```
TF_VAR_CUSTOM_CERTIFICATES = {"www_2027":{"certificate":"-----BEGIN CERTIFICATE-----\n...","private_key":"-----BEGIN PRIVATE KEY-----\n..."}}
```

Only needed where a zone uploads a custom certificate. Certificate packs, Total
TLS and Origin CA need nothing here: an Origin CA certificate is issued from a
CSR committed in `certificates.tfvars`, and its private key never leaves the
origin. Build the value with `jq -n --rawfile` as for `origin_pulls`. Each
private key lands in the saved plan and in `certificates` state in plain text,
and whoever holds it can serve the zone's hostnames as the zone, so a leak is
fixed by revoking at the issuing CA and uploading a replacement.

The `pages` layer takes one secret, wired in the same way and held in the
**`<account>-plan`** environment for the same reason:
**`TF_VAR_PAGES_PROJECT_SECRETS`**, a JSON object of encrypted environment
variable values keyed by project key, then `production` or `preview`, then
variable name.

```
TF_VAR_PAGES_PROJECT_SECRETS = {"admin_portal":{"production":{"SESSION_SECRET":"<value>"}}}
```

Only needed where a project lists `secret_names`. Cloudflare never returns a
secret once set, but Terraform records what it sent, so every value lands in the
saved plan and in `pages` state in plain text.

The `notifications` layer takes one secret, wired in the same way and held in
the **`<account>-plan`** environment for the same reason:
**`TF_VAR_NOTIFICATION_WEBHOOK_SECRETS`**, a JSON object keyed like the
`notification_webhooks` map, each entry carrying the webhook's `url`, its
cf-webhook-auth `secret`, or both.

```
TF_VAR_NOTIFICATION_WEBHOOK_SECRETS = {"noc_slack":{"url":"https://hooks.slack.com/services/..."},"ops_receiver":{"secret":"<random>"}}
```

Only needed where a webhook's URL is its own credential - Slack, Discord,
Google Chat, Feishu, Teams, a token in the query string - or a receiver checks
cf-webhook-auth. A generic URL with no credential in it stays in
`notifications.tfvars`. Both values land in the saved plan and in
`notifications` state in plain text; a leaked chat URL is revoked at the chat
service, not here.

On the apply environments, also set **Deployment branches** to `main` only, so a
branch cannot reach a write token.

## No live plan on a pull request

`terraform-plan.yml` is **manual only**. It does not run on pull requests.

I removed this on purpose. As the zone inventory grows, every pull request waits on
it: against 250 domains, one PR check took 25 minutes, even when the PR did not
touch zones, because every plan is paced by the [rate limiter](#api-rate-limiting).
The apply pipeline already plans and gates every change, so I judged this low risk -
and you can dispatch `terraform-plan.yml` against your branch before opening a PR.
What a pull request does get is `ci.yml`'s offline plan of the offline-plannable
layers it touches.

## Drift detection

[`drift-detection.yml`](drift-detection.yml) runs a read-only plan of every
account and layer at 02:17 UTC every night, and reports the result as **one
rolling GitHub issue** labelled `drift-detection`. It uses the same
`<account>-plan` environment and read-only token as `terraform-plan.yml`, so it
needs no new environment, token or secret. The job that writes the issue holds
no Cloudflare credential, only a `GITHUB_TOKEN` with `issues: write`.

The nightly run does nothing until the repository variable `TF_BACKEND_BUCKET`
is set, so the template itself and a new copy still being set up stay quiet
instead of failing every night. A manual run is never skipped.

Each pair lands in one of three buckets:

| Bucket | Meaning |
|---|---|
| **Changed outside Terraform** | Refresh found the resource different at Cloudflare from the last apply: a dashboard edit, an API call, another tool. Taken from the plan's `resource_drift`. |
| **An apply would change** | What the plan would do now. Reverts the above, and also catches code merged to `main` and never applied. |
| **Not checked** | The plan did not finish: an expired token, a [stale lock](#a-cancelled-run-left-the-state-locked), a zone merged but not applied yet. Reported as loudly as drift, because a pair nobody can plan is a pair nobody is watching. |

How the issue behaves, so nobody is alerted every night for the same thing:

- **Drift first found:** the issue is opened. This is the notification.
- **Same drift the next night:** the issue description is refreshed with the new
  "last checked" time. Editing a description notifies nobody.
- **Drift changes** (a new resource, one fixed, a pair failing): a comment is
  added, which notifies everyone on the issue.
- **A full run comes back clean:** the issue is closed with a comment.
- **A run narrowed by `account` or `layer`** writes to its run summary only and
  leaves the issue alone, because it cannot tell whether the rest are clean.

The issue carries resource addresses and actions only, like the plan summary.
Addresses include `for_each` keys such as zone names and record keys, so the
issue is as visible as the repository is. Attribute-level detail stays in the
run's `tfplan-<account>[-<env>]-<layer>-*` artifacts, kept for 3 days.

### Getting it to a person

GitHub's own notifications deliver it. Two optional repository variables decide
who they reach - see [VARIABLES_AND_SECRETS.md](../../VARIABLES_AND_SECRETS.md#1-repository-variables):

| Variable | Example | Effect |
|---|---|---|
| `DRIFT_ISSUE_ASSIGNEES` | `oncall-engineer,platform-lead` | Assigned when the issue opens. Assignees are emailed on open and on every change comment. An assignee who cannot be assigned (no repository access, a typo) is skipped with a warning, and the issue opens unassigned rather than not at all. |
| `DRIFT_ISSUE_MENTION` | `@yourorg/platform-oncall` | Written into the issue and every change comment. A team mention reaches every member, under each member's own notification settings. |

With neither set, only people watching the repository hear about it.

To route it to a **service desk** that raises tickets from inbound email, give the
desk a GitHub account with read access to this repository, set its notification
email to the desk's mailbox, and name it in `DRIFT_ISSUE_ASSIGNEES`. Every new
issue and change comment then arrives as an email and becomes a ticket, and the
close comment can resolve it. This uses a licensed seat, and it sends resource
addresses (zone names, record keys) out of GitHub into the desk, so agree it
with whoever owns both before setting it up. A desk with its own GitHub
integration can watch the `drift-detection` label instead.

### Things to know

- **Schedules run on the default branch only.** The cron is UTC, and GitHub can
  start a scheduled run late, or drop it at busy times. In a public repository,
  GitHub disables schedules after 60 days without repository activity.
- **If the run itself breaks** before it knows what to plan, there is no report
  and no issue. GitHub emails a failed scheduled run to whoever last edited the
  `cron` line, so that person hears about it.
- **It shares the `tf-plan-<account>-<scope>-<layer>` concurrency group, state lock
  and plan token** with manual plans. Applies use a separate `tf-…` group, so a
  nightly plan never cancels a queued apply; one that overlaps a running apply
  waits up to 5 minutes for its state lock, then reports the pair as not checked.
  `max-parallel: 2` keeps its draw on the token light. GitHub keeps only one
  *pending* job per group and cancels the older one when another queues, so a
  nightly plan and two manual plans of the same pair can cancel each other.
  Move the cron if your change window overlaps it.
- **To check now**, run it from the Actions tab. Leave `account` and `layer` at
  `all` if you want it to update the issue.

## Notes

**A manual plan of a new zone *and* its config in a zone-reading layer - `dns`,
`waf`, `load_balancing`, `r2`, every tier 3 layer but `zerotrust` - will fail that
layer's plan.** Those layers resolve the zone via `data "cloudflare_zone"`, and it
does not exist yet. Preview the `zones` layer only, or wait until the zone has been
applied.

This never blocks a merge - it is a manual preview, and `ci.yml`'s offline plan
does not resolve zones. `terraform-apply.yml` does not have the problem either:
its tier 3 plan job waits on the tier 2 apply job, so tier 3 is planned only after
the zone has been created, and a single apply run handles both changes together
unaided. (The job IDs count from zero - `plan-tier2` is the one displayed as
"plan (tier 3)", and it `needs` `apply-tier1`, displayed as "apply (tier 2)".)

**A plan that removes a zone setting shows destroys, and they are safe.**
`cloudflare_zone_setting` has no delete operation — the provider's `Delete` is an
empty function — so a destroy drops the resource from Terraform state and leaves
the value exactly as it is at Cloudflare. Dropping one setting from the baseline
therefore plans one destroy per zone, which trips the `Warn on planned destroys`
step and its warning about zones taking their DNS records with them. Read the
resource addresses: `module.zones[...].cloudflare_zone_setting.this["..."]` is
this case, `module.zones[...].cloudflare_zone.this` is the dangerous one.

**Lint rules live in [`.tflint.hcl`](../../.tflint.hcl) at the repository root**,
and `ci.yml` passes it to `tflint` by absolute path so `--recursive` keeps using
it as it descends into each layer instead of silently linting with defaults. It
sets `call_module_type = "local"` because the `lint` job deliberately does not
run `terraform init`, so no remote module is on disk to descend into.

**An account tfvars that assigns nothing is legal.** For example if `load_balancing.tfvars` is
commented-out, it is kept as a template. `tf-varfiles.sh` skips such
a file - passing it to Terraform buys nothing - and the orphan guard in `ci.yml`
skips it for the same reason. A file that assigns real variables that no layer
declares is still an error.

### A cancelled run left the state locked

Cancelling a plan or apply usually releases the lock on the way out. If the
runner is killed before it can, the lock object stays behind and every later run for that account and layer fails immediately:

```
Error: Error acquiring the state lock
Error message: operation error S3: PutObject, https response error StatusCode: 412
api error PreconditionFailed: At least one of the pre-conditions you specified did not hold.
Lock Info:
  ID:        0cad19f9-e895-589b-6622-33ddfc27a0ae
  Path:      <bucket>/account_a/prod/dns.tfstate
  Operation: OperationTypePlan
  Who:       runner@<runner host>
  Version:   1.14.6
  Created:   <timestamp the lock was taken>
```

The 412 is the backend's conditional write refusing to overwrite a lock that is
already there. Nothing is wrong with the state itself - a cancelled plan never writes state - so only the lock needs clearing:

1. Check the Actions tab for a still-running plan or apply for that pair. If
   there is one, the lock is real. Cancel that run and wait; it releases the
   lock itself. Compare the `Created` timestamp above against the clock -
   seconds old means live, not stale.
2. Run [`state-unlock.yml`](state-unlock.yml) with the account, the layer,
   the `ID` copied out of the error, and the layer name again as `confirm`.
   Leave `dry_run` ticked for the first run: it reports who took the lock and
   when, and releases nothing.
3. Re-run with `dry_run` unticked. Both runs wait for approval in the layer's
   `<account>-<layer>-apply` environment, like any state edit here: the job runs
   in that environment whether or not it is a dry run.
4. Re-run the plan.

If it was an **apply** rather than a plan that died, read the next plan
carefully before approving it. The lock says nothing about how far the
interrupted apply got; the plan does.

## Adding an account or a layer

Adding an **account**: create `deployment/accounts/<name>/` with its platform
files and an environment folder per environment, create `<name>-plan` and each
`<name>-<env>-plan` by hand, then re-run
[`bootstrap-environments.sh`](../scripts/bootstrap-environments.sh) for the
apply environments and `<name>-tags-apply`, and give each its own
scoped token. With a state bucket per scope, then run
[`bootstrap-state-backend.sh`](../scripts/bootstrap-state-backend.sh) with
`ONLY_ACCOUNT=<name>` for its buckets and R2 keys. No workflow edit. Give each folder a `tags.tfvars` too, or its resources
carry only the `managed-by` and `layer` tags.

Adding an **environment**: create `deployment/accounts/<account>/<env>/` with
`zones.tfvars` and the `<layer>.tfvars` files it needs, create
`<account>-<env>-plan` by hand, then run `bootstrap-environments.sh` with
`ONLY_SCOPE=<env>`, `bootstrap-account-tokens.sh` with
`TOKEN_ENVIRONMENT=<env>`, and with a state bucket per scope
`bootstrap-state-backend.sh` with `ONLY_SCOPE=<env>`. No workflow edit.

Adding a **layer**: create `deployment/layers/<product>/`, add
`<product>.tfvars` to each account folder or environment folder that should run
it, and create its apply environment in each (`ONLY_LAYER=<product>` with
`bootstrap-environments.sh`) holding its own token. With a state bucket per
scope the new environment also needs the scope's R2 keys:
`bootstrap-state-backend.sh` with `ROTATE=1`. A layer that owns an
account-wide singleton also gets a `scope.tf` declaring
`deployment_scope = "platform"`, or `"single"` if it needs an environment's
zones. If the layer takes a
`TF_VAR_` secret, add a conditional export for it to the plan step in
[`_terraform-run.yml`](_terraform-run.yml).

No edit to `terraform-plan.yml` or `terraform-apply.yml` - both derive the work
from `tf-matrix.sh` - unless the layer introduces a fourth dependency tier, in
which case `ci.yml` will tell you to add a stage pair to `terraform-apply.yml`.

The **`ci.yml` self-test does need updating**, and this is easy to miss because
the plan and apply pipelines will already be doing the right thing. The step
asserts the derivation against expectations that name layers explicitly, so a new
layer turns it red until it is added to:

- the per-layer loop that checks a `<layer>.tfvars` change selects only that layer;
- the `zones.tfvars` expectation, if the layer declares the `zones` variable;
- the tier 3 expectation, if the layer resolves a zone through a data source;
- the `tags.tfvars` expectation, if the layer declares `resource_tags`.

That is deliberate. The self-test exists so a mistake in the derivation cannot
merge silently, and a new layer landing in the wrong tier is exactly the mistake
it is there to catch - so it asks to be told what the answer should be rather
than reading it back from the thing under test.
