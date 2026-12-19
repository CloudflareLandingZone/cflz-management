# Variables & Secrets

Quick reference for every GitHub variable and secret the pipelines read: what it
is, which layer needs it, and where it goes. For the reasoning behind any of
it - token scopes, security trade-offs, rate limiting - see
[.github/workflows/README.md](.github/workflows/README.md).

## At a glance

| # | What | Where it goes | How many |
|---|---|---|---|
| 1 | [Repository variables](#1-repository-variables) | Repo **Settings → Secrets and variables → Actions → Variables** | 3, plus 2 optional |
| 2 | [Repository secrets](#2-repository-secrets), and the per-scope state keys | Repo **Settings → Secrets and variables → Actions → Secrets**; the state keys are environment secrets set by `bootstrap-state-backend.sh` | 1 to 3 |
| 3 | [Environments](#3-environments) | Repo **Settings → Environments** | Per account folder and per environment folder: 1 plan + one per layer it runs. Plus 1 tags environment per account |
| 4 | [`CLOUDFLARE_API_TOKEN`](#4-cloudflare_api_token---one-per-environment) | Environment secret, in **every** environment | 1 per environment |
| 5 | [Layer secrets (`TF_VAR_*`)](#5-layer-secrets-tf_var_) | Environment secret, the plan environment of the scope the layer runs in | Only for layers that use them |

`<account>` is a directory name under [deployment/accounts/](deployment/accounts/),
e.g. `account_a`. `<env>` is an environment folder inside it, e.g. `prod`.

An account tree has two levels, and each has its own environments, tokens and
secrets. Layers whose tfvars sit in the account folder (the platform scope) use
`<account>-plan` and `<account>-<layer>-apply`. Layers whose tfvars sit in an
environment folder use `<account>-<env>-plan` and
`<account>-<env>-<layer>-apply`. Everything below that says `<account>-plan` or
`<account>-<layer>-apply` applies to both: for an environment folder, read
`<account>-<env>` in place of `<account>`. An environment only needs the apply
environments of the layers it has a `<layer>.tfvars` for. `<account>-tags-apply`
is the exception: one per account, shared by every scope.

`bootstrap-account-tokens.sh` creates the platform set by default, and a separate
set named `terraform-<env>-...` with `TOKEN_ENVIRONMENT=<env>`, so dev and prod
never share a credential. `<layer>` is a directory name under
[deployment/layers/](deployment/layers/), e.g. `waf`.

Nothing here goes in a `.tf` or `.tfvars` file.

---

## 1. Repository variables

Not secret. Shared by every account and layer.

| Name | Example | What it is | Read by |
|---|---|---|---|
| `TF_BACKEND_BUCKET_PREFIX` | `yourorg-tfstate` | Name prefix of the state buckets, one per scope: `<prefix>-<account>-<scope>`, e.g. `yourorg-tfstate-account-a-prod`. **Set this or `TF_BACKEND_BUCKET`, never both** | plan, apply, drift, `state-forget`, `state-unlock` |
| `TF_BACKEND_BUCKET` | `yourorg-cloudflare-platform-tfstate` | The alternative: one R2 bucket for every scope's state. Only for an account tree with a single scope - see [section 2](#2-repository-secrets) | plan, apply, drift, `state-forget`, `state-unlock` |
| `TF_BACKEND_ENDPOINT` | `https://<state-account-id>.r2.cloudflarestorage.com` | S3-compatible endpoint of the account holding the state buckets | plan, apply, `state-forget`, `state-unlock` |
| `MODULES_APP_ID` | `1234567` | Numeric App ID of the modules-reader GitHub App (not the client ID or slug). **Only for private module forks**; leave unset when modules come from the Registry | every workflow that runs `terraform init`: all but `secret-scanning.yml` |
| `DRIFT_ISSUE_ASSIGNEES` | `oncall-engineer,platform-lead` | Optional. Comma-separated GitHub logins assigned to the drift issue when it opens. Each needs access to the repository. A service desk account goes here too | `drift-detection` |
| `DRIFT_ISSUE_MENTION` | `@yourorg/platform-oncall` | Optional. A user or team mention written into the drift issue and every change comment | `drift-detection` |

The two `DRIFT_` variables decide who hears about drift. With neither set, only
people watching the repository do. See [Drift
detection](.github/workflows/README.md#getting-it-to-a-person).

## 2. Repository secrets

Shared by every account and layer.

| Name | What it is | Read by |
|---|---|---|
| `R2_ACCESS_KEY_ID` | **Only with `TF_BACKEND_BUCKET`.** R2 API token ID, Object Read & Write on the shared state bucket only. With `TF_BACKEND_BUCKET_PREFIX` it is an environment secret instead, and must not exist here | plan, apply, `state-forget`, `state-unlock` |
| `R2_SECRET_ACCESS_KEY` | That token's secret. Same rule | plan, apply, `state-forget`, `state-unlock` |
| `MODULES_APP_PRIVATE_KEY` | The modules-reader App's private key - the whole `.pem`, header and footer lines included. **Only for private module forks** | every workflow that runs `terraform init`: all but `secret-scanning.yml` |

**State keys, per scope (`TF_BACKEND_BUCKET_PREFIX`).** Each account folder and
each environment folder has its own state bucket and its own R2 key pair, which
can read and write that bucket only. The pair is an environment secret in the
scope's plan environment and in each of its apply environments, under the same
two names, so a `dev` job holds nothing that opens `prod`'s state.
[`bootstrap-state-backend.sh`](.github/scripts/bootstrap-state-backend.sh)
creates the buckets and keys and sets the secrets; nothing is set by hand. Every
run fails while a repository- or organisation-level `R2_ACCESS_KEY_ID` or
`R2_SECRET_ACCESS_KEY` exists alongside the prefix, because it would stand in
for any environment missing its own.

**State keys, shared (`TF_BACKEND_BUCKET`).** The R2 keys are repository secrets
with read and write on the **whole** state bucket, so every plan and apply job -
a `dev` one included - can read and overwrite every scope's state, `prod`'s too,
and state holds secrets in plain text. Scopes are kept apart by state key, not
by credential, and every run warns about it once the tree has more than one
scope. To move off it, see
[Moving to a state bucket per scope](.github/workflows/README.md#moving-to-a-state-bucket-per-scope).

Never add a repository- or organisation-level `CLOUDFLARE_API_TOKEN`. It would
reach every environment that has none of its own, and it would hide the missing
token that `state-forget.yml` and `state-unlock.yml` use to recognise an
environment nobody set up (see [section 4](#4-cloudflare_api_token---one-per-environment)).
`bootstrap-environments.sh` refuses to run while a repository-level one exists.

Neither `MODULES_APP_*` setting is needed by default: every layer sources its
modules from the public Terraform Registry and `modules-auth`'s `repository` is
empty, so it skips itself. Only if you repoint the layers at private module
forks does the GitHub App come in: **Contents: Read-only** and nothing else,
installed on those forks only. Setup steps:
[Reading the private modules repository](.github/workflows/README.md#reading-the-private-modules-repository).

## 3. Environments

Per account folder and per environment folder, you need **one plan environment
and one apply environment per layer with a `<layer>.tfvars` in that folder**.
Each account also needs **one `<account>-tags-apply`** for the resource tags
job, shared by all its scopes.

| Environment | Reviewers | Deployment branches | Created by |
|---|---|---|---|
| `<account>-plan` | none | any (manual plans run from feature branches) | **you, by hand** |
| `<account>-<layer>-apply` | **required** | `main` only | [`bootstrap-environments.sh`](.github/scripts/bootstrap-environments.sh) |
| `<account>-<env>-plan` | none | any | **you, by hand** - one per environment folder |
| `<account>-<env>-<layer>-apply` | **required** | `main` only | [`bootstrap-environments.sh`](.github/scripts/bootstrap-environments.sh) |
| `<account>-tags-apply` | none - it only tags what an approved apply just output | `main` only | [`bootstrap-environments.sh`](.github/scripts/bootstrap-environments.sh) |

```bash
# Creates an apply environment for every <layer>.tfvars found in the tree, gated
# and main-only, plus <account>-tags-apply, main-only with no reviewers.
# ONLY_SCOPE=<env> limits it to one environment folder, e.g. to give dev its own
# reviewers; ONLY_SCOPE=platform to the account folders.
REVIEWER_TEAMS="cf-admins" bash .github/scripts/bootstrap-environments.sh
ONLY_SCOPE=dev REVIEWER_TEAMS="developers" bash .github/scripts/bootstrap-environments.sh
```

Re-run it whenever you add a layer, an account or an environment folder, or a
`<layer>.tfvars` lands in a folder that had none. It refuses to run while a
platform-only layer's tfvars sits in an environment folder, or a single-folder
layer's sits in two folders of one account (see `scope.tf` in
`deployment/README.md`). `state-forget.yml` and `state-unlock.yml` run inside the scope's
`<account>-<layer>-apply` or `<account>-<env>-<layer>-apply` environment for its
reviewer gate. They read only whether it holds a `CLOUDFLARE_API_TOKEN`, never
the token itself - see [section 4](#4-cloudflare_api_token---one-per-environment).

## 4. `CLOUDFLARE_API_TOKEN` - one per environment

Every environment holds its **own** `CLOUDFLARE_API_TOKEN`, scoped to one account
and one layer. Never reuse one token across two environments - that undoes the
layer split.

Scoped to one account means the **whole** account. A token made for an
environment folder is a separate credential, not a narrower one: `prod`'s `dns`
token can edit a `dev` zone, and its `workers` token a `dev` Worker. What keeps
environments apart is which GitHub Environment holds each token and who must
approve its apply. Zone-scoped grants can be narrowed by hand to an
environment's zones once they exist. State is the exception when
`TF_BACKEND_BUCKET_PREFIX` is set: each scope's R2 keys open that scope's bucket
only. See [section 2](#2-repository-secrets).

Set the token in **every** apply environment `bootstrap-environments.sh`
creates, whatever `ONLY_SCOPE` it ran with. `state-forget.yml` and
`state-unlock.yml` refuse an apply environment that holds no
`CLOUDFLARE_API_TOKEN`: GitHub creates a missing environment on first use, with
no reviewers, and the token is how they tell a bootstrapped one from that. The
script ends by listing the environments it covered that still lack one.

[`bootstrap-account-tokens.sh`](.github/scripts/bootstrap-account-tokens.sh)
creates most of them as account-owned tokens and writes them to a CSV. The
**Bootstrap token** column shows which CSV row goes in which environment. Delete
the CSV once they are all uploaded.

The table shows the platform set. For an environment folder, run the script
with `TOKEN_ENVIRONMENT=<env>`: the same tokens are named `terraform-<env>-...`
(`terraform-prod-dns-apply` goes in `<account>-prod-dns-apply`), and the
platform-only layers' tokens and the tags token are left out. Add
`TOKEN_ACCOUNT=<account>` to create only the tokens for layers that folder
holds a `<layer>.tfvars` for; the script then prints the exact environment for
each.

| Environment | Layer | Bootstrap token | Minimum scope |
|---|---|---|---|
| `<account>-plan` | all (plan only) | `terraform-plan` | Read-only: every `Read` permission group, at account and zone scope. That is how the bootstrap script builds it, and every layer added needs another product's Read |
| `<account>-account_governance-apply` | `account_governance` | `terraform-accountgovernance-apply` | `Account Settings:Edit` |
| `<account>-ai_gateway-apply` | `ai_gateway` | `terraform-aigateway-apply` | `AI Gateway:Edit` (the API names the same grant AI Gateway Write). Not `AI Gateway Run`. Can read and delete every gateway's logs - prompts and responses - as can the plan token's `AI Gateway:Read` |
| `<account>-bulk_redirects-apply` | `bulk_redirects` | *not created - make by hand* | `Account Filter Lists:Edit`, `Account Rulesets:Edit` |
| `<account>-certificates-apply` | `certificates` | `terraform-certificates-apply` | `SSL and Certificates:Edit`, `Zone:Read` - the same grant as `origin_pulls`, notably *not* `Zone:Edit` and *not* `DNS:Edit`. Can switch Universal SSL off, delete edge certificates and revoke Origin CA certificates |
| `<account>-d1-apply` | `d1` | `terraform-d1-apply` | `D1:Edit`. Also runs the post-apply migrations, which are queries over the D1 REST API, so it can read and rewrite the contents of every database in the account |
| `<account>-device_posture-apply` | `device_posture` | `terraform-deviceposture-apply` | `Zero Trust:Edit` |
| `<account>-devices-apply` | `devices` | `terraform-devices-apply` | `Zero Trust:Edit`. Decides what device traffic reaches Gateway at all |
| `<account>-dns-apply` | `dns` | `terraform-dns-apply` | `DNS:Edit`, `Zone:Read` |
| `<account>-gateway-apply` | `gateway` | `terraform-gateway-apply` | `Zero Trust:Edit`. Also covers the Zero Trust lists, custom DLP profiles and DNS locations the layer manages |
| `<account>-lists-apply` | `lists` | *not created - make by hand* | `Account Filter Lists:Edit` |
| `<account>-load_balancing-apply` | `load_balancing` | `terraform-loadbalancing-apply` | `Account Load Balancers:Edit`, `Zone Load Balancers:Edit`, `Zone:Read` |
| `<account>-logpush-apply` | `logpush` | `terraform-logpush-apply` | `Logs:Edit` (account + zone), `Zone:Read`; `Zero Trust: PII Read` for Access/Gateway/DEX datasets |
| `<account>-notifications-apply` | `notifications` | `terraform-notifications-apply` | `Notifications:Edit` (the API names the same grant Notifications Write); `Zone:Read` if a policy names a `zone_key`. Can repoint any alert at a destination of its choosing, or switch one off |
| `<account>-origin_pulls-apply` | `origin_pulls` | `terraform-originpulls-apply` | `SSL and Certificates:Edit`, `Zone:Read` - notably *not* `Zone:Edit` and *not* `DNS:Edit` |
| `<account>-pages-apply` | `pages` | `terraform-pages-apply` | `Cloudflare Pages:Edit`; `Zone:Read` + `DNS:Edit` if a custom domain names a `zone_key`. Nothing in Zero Trust - Access for a project is the `zerotrust` layer's. Can change what a production site serves, and read every plain env var |
| `<account>-r2-apply` | `r2` | `terraform-r2-apply` | `Workers R2 Storage:Edit`; `Zone:Read` + `DNS:Edit` if a bucket has a custom domain |
| `<account>-rules-apply` | `rules` | *not created - make by hand* | Edit on the zone-level cache, late transform, origin, dynamic redirect and config settings ruleset phases, and `Zone:Read` - one permission group per phase, listed in the layer's `providers.tf`. Origin rules need **Zone > Origin Rules > Edit** specifically. Without it, creating a zone's first `http_request_origin` ruleset fails with `403 request is not authorized`, while cache rules in the same apply still succeed. Single Redirects need **Zone > Single Redirect > Edit** (the API calls it Dynamic URL Redirects Write), which can redirect any URL on the zones the token covers. Configuration Rules need **Zone > Config Rules > Edit** (the API calls it Config Settings Write), which can lower the SSL mode for any hostname on the zones the token covers, without `Zone Settings:Edit` |
| `<account>-tags-apply` | none - the resource tags job | `terraform-tags-apply` | Resource Tagging write at account scope, plus zone scope for zone tags. Beta groups, found by name - never `Access: Tags` |
| `<account>-tunnels-apply` | `tunnels` | `terraform-tunnels-apply` | `Cloudflare Tunnel:Edit`; `Cloudflare One Connector: WARP Write` if `mesh_nodes` is set; `Zone:Read` + `DNS:Edit` if an ingress rule names a `zone_key` |
| `<account>-turnstile-apply` | `turnstile` | `terraform-turnstile-apply` | `Turnstile:Edit` (the API names the same grant Turnstile Sites Write). Reaches widgets and nothing else - but reading a widget returns its secret key, so it is not a low-value credential |
| `<account>-waf-apply` | `waf` | `terraform-waf-apply` | `Zone WAF:Edit`, `Zone:Read` |
| `<account>-wan-apply` | `wan` | `terraform-wan-apply` | `Magic Transit:Edit` |
| `<account>-workers-apply` | `workers` | `terraform-workers-apply` | `Workers Scripts:Edit`, `Workers KV Storage:Edit`, `Zone:Read`; `D1:Read` if a Worker binds a D1 database, to resolve its key by name - the databases are the `d1` layer's; `Queues:Edit` if queues are declared; `Workers Routes:Edit` if routes are declared; `DNS:Edit` for a custom domain |
| `<account>-zerotrust-apply` | `zerotrust` | `terraform-zerotrust-apply` | `Access: Organizations, Identity Providers, and Groups:Edit`, `Access: Apps and Policies:Edit`, `Access: Service Tokens:Edit` |
| `<account>-zones-apply` | `zones` | `terraform-zone-apply` | `Zone:Edit`, `DNS:Edit`, `Zone Settings:Edit`; `Bot Management:Edit` if bot management is configured. Managing rate plans needs `Billing:Read` + `Billing:Write`, on a separate token for that run |

Scopes come from each layer's `providers.tf` where it documents them, and from
the resources the layer manages where it does not.

The bootstrap tokens are not an exact match for this column. Several are broader:

- `terraform-wan-apply` adds Magic Firewall, Magic Network Monitoring and Magic WAN
  to Magic Transit.
- `terraform-zerotrust-apply` takes every Zero Trust and Access write group,
  including the `Zero Trust:Edit` that `gateway`, `device_posture` and `devices`
  hold.
- `terraform-workers-apply` also carries `Pages:Edit`, `Workers R2 Storage:Edit`
  and `Secrets Store:Edit`, among others. `Pages:Edit` undoes the split that gives
  `pages` a layer of its own.
- `terraform-r2-apply` adds R2 Data Catalog and R2 SQL.
- The conditional grants above are granted unconditionally: `Zone:Read` and
  `DNS:Edit` for `r2`, `tunnels` and `pages`, and `Zero Trust: PII Read` for
  `logpush`.

Two fall short of the column: `terraform-waf-apply` has no `Zone:Read`, and
`terraform-workers-apply`, broad as it is, has no `Zone:Read` or `DNS:Edit` - the
latter needed for a Worker custom domain. Run the script with
`DRY_RUN=1` to see exactly what each token would get, and adjust by hand where the
difference matters.

## 5. Layer secrets (`TF_VAR_*`)

Only eight layers take a secret besides their token. Each is a JSON object keyed
the same way as the matching map in that layer's `.tfvars`.

These go in the **plan environment of the scope the layer runs in** -
`<account>-plan`, or `<account>-<env>-plan` for a layer in an environment
folder - not the apply one. The plan step is what reads `TF_VAR_*`; apply runs
the saved plan and never re-reads them. A layer that runs in more than one
scope, such as `notifications` at platform and in `prod`, needs its secret in
each scope's plan environment, with that scope's values.

| Secret name | Layer | Keyed like | Wired into the pipeline? | Example value |
|---|---|---|---|---|
| `TF_VAR_IDENTITY_PROVIDER_SECRETS` | `zerotrust` | `identity_providers` | Yes, on every `zerotrust` plan - **must be set**; `{}` only with no OAuth-type provider | `{"entra_id":"<client secret>"}` |
| `TF_VAR_CUSTOM_CERTIFICATES` | `certificates` | `certificate_key` references in `custom_certificates` | Yes, only when set | `{"www_2027":{"certificate":"-----BEGIN CERTIFICATE-----\n...","private_key":"-----BEGIN PRIVATE KEY-----\n..."}}` |
| `TF_VAR_DEVICE_POSTURE_INTEGRATION_SECRETS` | `device_posture` | `device_posture_integrations` | Yes, only when set | `{"intune":{"client_secret":"<client secret>"}}` |
| `TF_VAR_LOGPUSH_DESTINATION_SECRETS` | `logpush` | `logpush_jobs` | Yes, only when set | `{"audit_archive":"r2://<bucket>/audit/{DATE}?account-id=<id>&access-key-id=<key id>&secret-access-key=<secret>"}` |
| `TF_VAR_LOGPUSH_OWNERSHIP_CHALLENGES` | `logpush` | `logpush_jobs` | Yes, only when set | `{"primary_http_requests":"<challenge token>"}` |
| `TF_VAR_NOTIFICATION_WEBHOOK_SECRETS` | `notifications` | `notification_webhooks` | Yes, only when set | `{"noc_slack":{"url":"https://hooks.slack.com/services/..."},"ops_receiver":{"secret":"<random>"}}` |
| `TF_VAR_ORIGIN_PULL_CERTIFICATES` | `origin_pulls` | `certificate_key` references in `origin_pulls` | Yes, only when set | `{"api_origin":{"certificate":"-----BEGIN CERTIFICATE-----\n...","private_key":"-----BEGIN PRIVATE KEY-----\n..."}}` |
| `TF_VAR_PAGES_PROJECT_SECRETS` | `pages` | `pages_projects`, then environment | Yes, only when set | `{"admin_portal":{"production":{"SESSION_SECRET":"<value>"}}}` |
| `TF_VAR_WAN_IPSEC_TUNNEL_PSKS` | `wan` | `wan_ipsec_tunnels` | Yes, only when set | `{"london_primary":"<psk>","london_secondary":"<psk>"}` |
| `TF_VAR_WAN_BGP_MD5_KEYS` | `wan` | the `wan_gre_tunnels` / `wan_ipsec_tunnels` entries that set `bgp_customer_asn` | Yes, only when set | `{"<peering tunnel key>":"<md5 key>"}` |

Notes:

- **Only set what you use** - except the `zerotrust` one. An empty
  `logpush_jobs`, `device_posture_integrations` or `wan_ipsec_tunnels` needs no
  secret. The plan fails for a secret keyed to something that is not declared.
- **zerotrust:** platform-only, so this lives in `<account>-plan` only. The
  pipeline exports `TF_VAR_IDENTITY_PROVIDER_SECRETS` on every `zerotrust` plan, set or not. Unset, it reaches Terraform as an empty string and the
  `zerotrust` plan fails with `Missing expression`. `{}` is valid only on an
  account that declares no OAuth-type identity provider: every `azureAD`, `oidc`,
  `okta`, `google` and similar provider needs its secret here, or the plan fails.
- **certificates:** only needed where a zone uploads a custom certificate;
  certificate packs, Total TLS and Origin CA need nothing here. Build it with
  `jq -n --rawfile` as for `origin_pulls`, the certificate being the leaf
  followed by its intermediates. The private key lands in that layer's state
  in plain text. An Origin CA certificate is issued from a CSR committed in
  `certificates.tfvars`; its private key stays on the origin.
- **device_posture:** most integration types take `client_secret`; Uptycs takes
  `client_key` and `client_secret`; a custom integration takes
  `access_client_secret`.
- **notifications:** only needed where a webhook's URL is its own credential -
  Slack, Discord, Google Chat, Feishu, Teams, a token in the query string - or
  a receiver checks the `cf-webhook-auth` header. Each entry sets `url`,
  `secret` or both. A generic URL with no credential in it stays in
  `notifications.tfvars`, and the plan fails for a webhook with a URL in both
  places, or in neither, and for a credential-shaped URL in the file.
- **origin_pulls:** only needed where a zone uploads a client certificate of
  its own; a zone running on the certificate Cloudflare presents by default
  needs nothing here. PEM is line-structured, so the newlines have to survive -
  build the value with `jq -n --rawfile cert x.crt --rawfile key x.key
  '{<certificate_key>: {certificate: $cert, private_key: $key}}'` rather than
  pasting. Both the certificate and its private key land in that layer's
  state in plain text, and the private key is an identity the origin has been
  told to trust.
- **pages:** only needed where a project lists `secret_names`. Keyed by project
  key, then `production` or `preview`, then variable name. The plan fails for a
  declared name with no value and for a value nobody declares. Never use a
  framework public prefix (`VITE_`, `NEXT_PUBLIC_`, ...) for a secret - the build
  inlines it into browser JavaScript, and the plan refuses it.
- **logpush:** a destination whose URI carries a credential (R2, Splunk HEC,
  Datadog, Azure SAS) goes in `TF_VAR_LOGPUSH_DESTINATION_SECRETS` and is left
  out of `logpush.tfvars`. One with no credential (S3, GCS) stays in
  `destination_conf`.
- **wan:** both are optional. Without `TF_VAR_WAN_IPSEC_TUNNEL_PSKS` each
  IPsec tunnel gets a PSK Cloudflare generates, visible only in the dashboard.
  One PSK per tunnel, 32+ random characters (the plan refuses fewer than 16),
  never reused. `TF_VAR_WAN_BGP_MD5_KEYS` only applies to a tunnel that sets
  `bgp_customer_asn`, and the plan fails for a key on one that does not.
- The `<account>-plan` environment has no reviewer gate, so anyone who can
  dispatch a plan can reach these. Every one also lands in the saved plan and in
  that layer's state in plain text. Scope each credential as narrowly as its
  provider allows.

### Layers with nothing extra

`account_governance`, `ai_gateway`, `bulk_redirects`, `d1`, `devices`, `dns`, `gateway`, `lists`,
`load_balancing`, `r2`, `rules`, `tunnels`, `turnstile`, `waf`, `workers` and
`zones` need only their `CLOUDFLARE_API_TOKEN`. So does `origin_pulls`, unless a zone in it
uploads a certificate of its own, `certificates`, unless a zone uploads a custom
certificate, `pages`, unless a project lists
`secret_names`, and `notifications`, unless a webhook's URL is a credential or
carries a `cf-webhook-auth` secret. Workers secrets live in Cloudflare Secrets
Store and are referenced by name in `workers.tfvars`.

---

## Setting a secret safely

Pipe the value in, or type it at the prompt. Never pass it as a command-line
argument: it ends up in shell history, and a stray newline or space makes
Cloudflare reject the token with 6003/6111.

```bash
# Prompts for the value
gh secret set CLOUDFLARE_API_TOKEN --repo <owner/repo> --env <account>-waf-apply

# JSON and PEM values: pipe from a file, then delete the file
gh secret set TF_VAR_LOGPUSH_DESTINATION_SECRETS --repo <owner/repo> --env <account>-plan < logpush.json
gh secret set MODULES_APP_PRIVATE_KEY --repo <owner/repo> < app.pem

# Repository variable
gh variable set TF_BACKEND_BUCKET_PREFIX --repo <owner/repo> --body "yourorg-tfstate"
```

```powershell
# PowerShell: -Raw keeps the PEM's newlines intact
Get-Content app.pem -Raw | gh secret set MODULES_APP_PRIVATE_KEY --repo <owner/repo>
```

## Bootstrap script inputs

These are shell variables for running the bootstrap scripts on your own machine.
They are **not** stored in GitHub.

| Script | Variable | Required | What it is |
|---|---|---|---|
| `bootstrap-account-tokens.sh` | `CLOUDFLARE_ACCOUNT_ID` | yes (prompts) | Target account ID |
| | `CLOUDFLARE_USER_TOKEN` | yes (prompts) | User API token with `Account API Tokens:Edit`. Delete it afterwards. |
| | `CSV_OUTPUT_PATH` | no (prompts) | Where to write the token CSV. Default name includes the environment. Refuses to overwrite a non-empty file |
| | `ONLY_TOKEN` | no | Create one token only, e.g. `terraform-waf-apply` |
| | `TOKEN_ENVIRONMENT` | no | Environment folder name, e.g. `prod`. Creates that environment's `terraform-<env>-...` set instead of the platform set. Must exist as a folder in some account |
| | `TOKEN_ACCOUNT` | no | Account folder name. Only creates tokens for layers with a `<layer>.tfvars` in that folder (or its `TOKEN_ENVIRONMENT` subfolder) |
| | `DRY_RUN` | no | `1` = print payloads, create nothing |
| `bootstrap-environments.sh` | `REVIEWER_TEAMS` or `REVIEWER_USERS` | one of them, unless `ONLY_LAYER=tags` | Space-separated team slugs or usernames |
| | `PREVENT_SELF_REVIEW` | no (default `true`) | Needs a second reviewer to be workable |
| | `WAIT_TIMER` | no (default `0`) | Minutes before approval is offered |
| | `DEPLOY_BRANCH` | no (default `main`) | Only branch allowed to apply |
| | `ONLY_SCOPE` | no | `platform`, or one environment folder name, e.g. `dev`. Run once per scope to give each its own reviewers |
| | `ONLY_LAYER` | no | Create environments for one layer only, or `tags` for the tags environment |
| | `REPO` | no | `owner/name`, defaults to the origin remote |
| | `DRY_RUN` | no | `1` = print changes, touch nothing |
| `bootstrap-state-backend.sh` | `TF_BACKEND_BUCKET_PREFIX` | yes, unless the repository variable is set | Name prefix of the per-scope state buckets |
| | `TF_BACKEND_ENDPOINT` | yes, unless the repository variable is set | The state account's R2 endpoint. The account ID is read from it |
| | `CLOUDFLARE_USER_TOKEN` | yes (prompts) | API token on the state account with `Account API Tokens:Edit` and `Workers R2 Storage:Edit`. Delete it afterwards |
| | `ONLY_ACCOUNT`, `ONLY_SCOPE` | no | One account folder; `platform` or one environment folder name |
| | `ROTATE` | no | `1` = roll the keys of a scope that already has them and set them again in all its environments. Needed after adding an environment to the scope |
| | `R2_JURISDICTION`, `R2_LOCATION_HINT` | no | Jurisdiction (`default`, `eu`, `fedramp`) and location hint for new buckets |
| | `REPO` | no | `owner/name`, defaults to the origin remote |
| | `DRY_RUN` | no | `1` = list buckets and environments, touch nothing |

## Not a GitHub setting

The Cloudflare account ID is configuration, not a secret. It goes in
`deployment/accounts/<account>/account.tfvars` as `cloudflare_account_id`, and
every layer reads it from there.

## When a run says something is missing

| Error in the run                                                                             | Fix                                                                                            |
| ----------------------------------------------------------------------------------------------| ------------------------------------------------------------------------------------------------|
| `missing secret CLOUDFLARE_API_TOKEN (environment '<name>')`                                 | Add the token to that environment ([section 4](#4-cloudflare_api_token---one-per-environment)) |
| `missing secret R2_ACCESS_KEY_ID` / `R2_SECRET_ACCESS_KEY`                                   | With `TF_BACKEND_BUCKET_PREFIX`: the named environment has no state keys. Run `bootstrap-state-backend.sh` with `ROTATE=1` for that scope. With `TF_BACKEND_BUCKET`: repository secrets ([section 2](#2-repository-secrets)) |
| `missing variable TF_BACKEND_BUCKET_PREFIX ... or TF_BACKEND_BUCKET` / `TF_BACKEND_ENDPOINT` | Repository variables ([section 1](#1-repository-variables))                                    |
| `both TF_BACKEND_BUCKET and TF_BACKEND_BUCKET_PREFIX are set`                                | Delete one. The prefix is the per-scope layout                                                 |
| `TF_BACKEND_BUCKET_PREFIX is set, but R2_ACCESS_KEY_ID ... exists as a repository or organisation secret` | Delete the repository-level R2 secrets ([section 2](#2-repository-secrets))       |
| `403` / `AccessDenied` from `terraform init`                                                 | The environment's R2 keys are for another bucket, or the bucket does not exist. Re-run `bootstrap-state-backend.sh` with `ROTATE=1` for that scope |
| `variable MODULES_APP_ID is not numeric`                                                     | Use the App ID, not the client ID or slug                                                      |
| `MODULES_APP_PRIVATE_KEY has no -----BEGIN ... PRIVATE KEY----- line` or `is 1 line(s) long` | Re-set the secret by piping the whole `.pem` in                                                |
| `Malformed API token` / `contains whitespace`                                                | Re-set the token by piping it in, from the token's own reveal view                             |
| `Wrong credential type` / `cfk_ prefix`                                                      | That is a Global API Key. Create an API token instead.                                         |
| `missing variable MODULES_APP_ID` / `missing secret MODULES_APP_PRIVATE_KEY`                 | Repository variable and secret ([sections 1](#1-repository-variables) and [2](#2-repository-secrets)) |
| `Missing expression` on `<value for var.identity_provider_secrets>`                          | Set `TF_VAR_IDENTITY_PROVIDER_SECRETS` in `<account>-plan` - `{}` if there are none            |
| `Token did not verify` (warning)                                                             | Token revoked, expired, or scoped to a different account                                       |
| `Error acquiring the state lock` / `PreconditionFailed`                                      | A cancelled run left the lock behind - see [A cancelled run left the state locked](.github/workflows/README.md#a-cancelled-run-left-the-state-locked) |
