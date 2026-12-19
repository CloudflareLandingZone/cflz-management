# `deployment` - the deployment template

Everything you edit lives here. The modules, each in its own [`terraform-cloudflare-lz-<module>` repository](https://github.com/orgs/CloudflareLandingZone/repositories), stay agnostic: flat arguments, real IDs, one resource group each, no knowledge of accounts, keys or profiles. You should avoid editing ".tf" files directly within target environments, as this repository follows an upstream and downstream architectural pattern. You maintain your canonical template repository, which is then copied or forked to target customer repositories where edits are restricted to `.tfvars` files. Any modifications to `.tf` orchestrators or underlying modules should take place in the upstream repository first, before being propagated downstream.

## Directory Structure

```text
deployment/
├── layers/                            # code, shared by every account
│   ├── account_governance/            # own state: members, user groups, RBAC
│   ├── ai_gateway/                    # own state: AI gateways, caching, rate and spend limits, DLP, guardrails, dynamic routes
│   ├── bulk_redirects/                # own state: URL redirect lists and execution ruleset
│   ├── certificates/                  # own state: Universal SSL, Total TLS, advanced certificate packs, custom certificates, Origin CA
│   ├── d1/                            # own state: D1 databases; schema migrations applied after apply
│   ├── device_posture/                # own state: device posture checks, MDM and EDR integrations
│   ├── devices/                       # own state: Cloudflare One Client settings, device profiles, split tunnels
│   ├── dns/                           # own state: per-zone DNS records
│   ├── gateway/                       # own state: SWG egress filtering, TLS inspection, root CA, lists, DLP profiles, DNS locations
│   ├── lists/                         # own state: account-level IP, ASN and hostname lists
│   ├── load_balancing/                # own state: monitors, pools, zone load balancers
│   ├── logpush/                       # own state: Logpush jobs, account and zone log streams
│   ├── notifications/                 # own state: notification policies and webhook destinations
│   ├── origin_pulls/                  # own state: Authenticated Origin Pulls, client certificates, per-hostname edge-to-origin mTLS
│   ├── pages/                         # own state: Pages projects, branch deployment rules, bindings, custom domains
│   ├── r2/                            # own state: buckets, CORS, lifecycle, retention, domains
│   ├── rules/                         # own state: cache, transform, origin, redirect and configuration rules
│   ├── tunnels/                       # own state: Cloudflare Tunnels, public hostnames, private network routes
│   ├── turnstile/                     # own state: Turnstile widgets, the sitekey and secret a form is protected by
│   ├── waf/                           # own state: firewall custom rules, rate limiting, managed rulesets, bot traffic rules
│   ├── wan/                           # own state: Magic WAN IPsec and GRE tunnels, BGP, static routes
│   ├── workers/                       # own state: Worker scripts, KV namespaces, queues, D1 bindings, routes, crons
│   ├── zerotrust/                     # own state: Zero Trust organisation, IdPs, Access groups, policies, applications, service tokens
│   └── zones/                         # own state: zones, TLS posture, settings, bot management
└── accounts/                          # config, one tree per Cloudflare account
    ├── account_a/                     # PLATFORM: the account itself, one state per layer
    │   ├── account.tfvars             # account id       -> every layer, every environment below
    │   ├── account_governance.tfvars  # dashboard access -> account_governance
    │   ├── device_posture.tfvars      # posture checks   -> device_posture
    │   ├── devices.tfvars             # device profiles  -> devices
    │   ├── gateway.tfvars             # egress filtering -> gateway
    │   ├── lists.tfvars               # shared lists     -> lists
    │   ├── logpush.tfvars             # account log streams -> logpush
    │   ├── notifications.tfvars       # account-wide alerting -> notifications
    │   ├── tags.tfvars                # resource tags    -> zerotrust
    │   ├── wan.tfvars                 # site tunnels     -> wan
    │   ├── zerotrust.tfvars           # Access posture   -> zerotrust
    │   ├── prod/                      # WORKLOADS: one environment, its own state per layer
    │   │   ├── ai_gateway.tfvars      # LLM proxies      -> ai_gateway
    │   │   ├── bulk_redirects.tfvars  # URL redirects    -> bulk_redirects
    │   │   ├── certificates.tfvars    # edge/origin TLS  -> certificates
    │   │   ├── d1.tfvars              # D1 inventory     -> d1, workers
    │   │   ├── dns.tfvars             # DNS records      -> dns
    │   │   ├── load_balancing.tfvars  # load balancers   -> load_balancing
    │   │   ├── notifications.tfvars   # alerts on prod zones -> notifications
    │   │   ├── origin_pulls.tfvars    # origin mTLS      -> origin_pulls
    │   │   ├── pages.tfvars           # Jamstack sites   -> pages
    │   │   ├── r2.tfvars              # object storage   -> r2
    │   │   ├── rules.tfvars           # traffic rules    -> rules
    │   │   ├── tags.tfvars            # resource tags    -> zones, r2, workers, d1
    │   │   ├── tunnels.tfvars         # Cloudflare Tunnel -> tunnels
    │   │   ├── turnstile.tfvars       # Turnstile widgets -> turnstile
    │   │   ├── waf.tfvars             # firewall rules   -> waf
    │   │   ├── workers.tfvars         # edge compute, KV, queues -> workers
    │   │   ├── zone_config.tfvars     # zone settings    -> zones
    │   │   └── zones.tfvars           # zone inventory   -> zones, and every layer in prod/ that declares `zones`
    │   ├── dev/                       # another environment: only the layers it needs
    │   │   ├── dns.tfvars
    │   │   ├── tags.tfvars
    │   │   └── zones.tfvars
    │   └── test/
    │       ├── dns.tfvars
    │       ├── tags.tfvars
    │       ├── waf.tfvars
    │       └── zones.tfvars
    └── account_b/
        ├── ...                        # platform files
        └── prod/
            └── ...
```

Each layer is a root module with its own state file, holding `terraform.tf`, `providers.tf`, `variables.tf`, `locals*.tf`, one `<subject>.tf`, `preflight.tf`, `outputs.tf` and its own `defaults.auto.tfvars` where platform baselines apply. Where they apply, a layer also carries `zone_lookup.tf` (or another `*_lookup.tf`) for the names it resolves through the API, `tags.tf` for [resource tags](../.github/workflows/README.md#resource-tags), `tier.tf` for a declared apply tier, and `imports.tf` for adopting what already exists at Cloudflare. `zerotrust` also has a `modules/schema` directory, a local child module that holds the Access rule set type once, and a `tests/` directory of offline `terraform test` files; see [CONTRIBUTING.md](../CONTRIBUTING.md#module-conventions).

Every `module` block sources a released module from the Terraform Registry, `CloudflareLandingZone/lz-<module>/cloudflare`, pinned to an exact `version`. The module code lives in its own `terraform-cloudflare-lz-<module>` repository, not here. To take a module release, bump that `version` in a pull request of its own. To use private forks of the modules instead, point `source` at a fork at a `?ref=` tag and set up [modules-auth](../.github/workflows/README.md#reading-the-private-modules-repository).

Layers are named after the Cloudflare product they manage, with no artificial numeric prefixes in directory names. Instead, execution ordering is determined by real infrastructure dependencies and enforced through a sequential multi-tier pipeline model.

## Platform and environments

An account tree has two levels, and the folder a file sits in decides which one it belongs to.

| Level | Folder | Holds | State key | GitHub Environments |
|---|---|---|---|---|
| Platform | `accounts/<account>/` | What the account has one of: who can sign in, Zero Trust, Gateway, device settings, WAN, shared lists, account log streams, account-wide alerts | `<account>/<layer>.tfstate` | `<account>-plan`, `<account>-<layer>-apply` |
| Environment | `accounts/<account>/<env>/` | The workloads of one environment: its zones and everything attached to them, plus its own Workers, buckets, databases and tunnels | `<account>/<env>/<layer>.tfstate` | `<account>-<env>-plan`, `<account>-<env>-<layer>-apply` |

Every subfolder of an account is an environment. `prod`, `dev` and `test` are examples: to add one, create the folder and put tfvars in it. The name is lowercase letters, digits and underscores, because it ends up in state keys and GitHub Environment names; `platform` and `all` are reserved.

**A layer runs in a folder only if that folder holds its `<layer>.tfvars`.** `accounts/account_a/prod/waf.tfvars` means the `waf` layer runs for prod, with prod's state. No file, no run, no state. So the file listing of a folder is the list of what it deploys. Shared inventory files (`zones.tfvars`, `d1.tfvars`, `tags.tfvars`, `zone_config.tfvars`) are still routed to layers by the variables they assign, but they do not switch a layer on by themselves, apart from `zones.tfvars`, which is the `zones` layer's own file.

**Each environment is isolated.** It has its own state per layer, its own plan and apply environments (so its own reviewers, tokens and `TF_VAR_` secrets) and its own tfvars. A run with `environment=dev` reads `dev/` and nothing from `prod/`, so somebody working on dev cannot plan a change to prod, and a dev apply does not wait on prod's approvers.

**An environment inherits `account.tfvars` and nothing else.** It is the same Cloudflare account, so the account ID comes from the account folder; an `account.tfvars` inside an environment folder fails the run. Every other file is read only from the folder the layer runs in. Logical keys are local to a folder too: `primary` in `prod/zones.tfvars` and `primary` in `dev/zones.tfvars` are different zones.

**Platform-only layers.** `account_governance`, `gateway`, `devices`, `device_posture`, `zerotrust` and `wan` manage things an account has exactly one of, so each carries a `scope.tf` holding `locals { deployment_scope = "platform" }`. Their tfvars in an environment folder fails `tf-matrix.sh`, and with it every plan, apply and CI run, because two states would each try to own the same object. Every other layer can run at either level:

- `lists`, `logpush`, `notifications`, `tunnels` and `waf` have an account-level use (a blocklist every environment's WAF reads by name, the audit log stream, incident alerts, a private-network tunnel, the account-level WAF) and an environment-level one (a list only prod uses, a zone's HTTP request logs, alerts filtered to prod's zones, a tunnel publishing a prod hostname, zone WAF policies).
- A layer at platform level in a folder with no `zones.tfvars` is given an empty zone inventory, so anything there that names a `zone_key` fails its preflight. Config about a zone belongs in the environment that owns the zone.
- **Single-folder layers.** `bulk_redirects` owns the account's one `http_request_redirect` ruleset but needs the zones of the folder it runs in, so it can't be platform-only. Its `scope.tf` holds `locals { deployment_scope = "single" }` instead: its tfvars may sit in any one folder of an account, the account folder or an environment, and in two folders fails `tf-matrix.sh` like a misplaced platform-only file. Two states holding the same entry point would overwrite each other's rules on alternate applies, with no error from either.
- The account-level WAF in `waf` (`account_waf_enabled`) and a tunnel virtual network with `is_default_network = true` are one object per account inside a layer that otherwise runs anywhere. Keep each in one folder per account. Only `ci.yml`'s config guard checks it; a plan or apply does not.

**What is not isolated.** Environments share one Cloudflare account, so account-scoped names are shared: two environments cannot both create a Worker, R2 bucket, list, tunnel or Pages project of the same name, and the account-wide singletons above are set in one folder only. Prefix or suffix account-scoped names with the environment. Tokens are per environment but account-scoped permissions reach the whole account: prod's `workers` token can edit dev's Workers. Zone-scoped tokens can be narrowed to an environment's zones by hand once they exist. State is isolated only when `TF_BACKEND_BUCKET_PREFIX` is set: each scope then has its own state bucket and its own R2 keys, held as secrets of that scope's GitHub Environments. With one shared bucket (`TF_BACKEND_BUCKET`) and repository-level keys, any job, a dev plan included, can read prod's state and the secrets it holds. See [A state bucket per scope](../.github/workflows/README.md#a-state-bucket-per-scope).

Apply one environment at a time (`environment=dev`, then `environment=prod`). With `environment=all` a failed or declined dev plan or apply fails the whole tier, and prod and every later tier stop with it.

**Accounts with no environment folders.** Environment folders are optional. An account with every file in the account folder is a single platform scope with the same state keys as before environments existed (`<account>/<layer>.tfstate`), so nothing has to move.

> **Breaking change for existing accounts.** A layer used to run for every account, whether or not the account had a `<layer>.tfvars`. It now runs only where that file exists. A layer an account deployed from its `defaults.auto.tfvars` alone, or only from shared files such as `zones.tfvars` and `tags.tfvars`, stops being planned after the upgrade, and what its state holds stays at Cloudflare, unmanaged. Before upgrading, list the account's state objects in the bucket and add a `<layer>.tfvars` for every one that has none. A file holding only comments is enough to keep the layer running.

### Moving a layer into an environment

Moving `waf.tfvars` from the account folder into `prod/` changes its state key from `<account>/waf.tfstate` to `<account>/prod/waf.tfstate`. The pipeline does not move state: the next prod plan would start from an empty state and propose creating everything again, and the old state would be left behind with nothing planning it.

1. Open one pull request that moves the tfvars into the environment folder, with the `zones.tfvars` entries (and any `tags.tfvars` or `d1.tfvars` entries) the layer references. Keep every logical key as it was: a renamed key is a new resource address, and the plan destroys and recreates it.
2. Create the `<account>-<env>-plan` and `<account>-<env>-<layer>-apply` environments and their tokens. `bootstrap-environments.sh` reads the working tree, so run it from the pull request's branch.
3. Check nothing is using the old key: no plan, apply or drift run in progress for the layer, and no `<account>/<layer>.tfstate.tflock` object in the bucket. Do not apply the layer again until the move is merged.
4. Copy the state object in the R2 bucket from `<account>/<layer>.tfstate` to `<account>/<env>/<layer>.tfstate`, with any S3 client or the dashboard. Copy the `.tfstate` object only, never a `.tflock`. With a state bucket per scope the destination is the environment's own bucket (`<prefix>-<account>-<env>`), under the same key, and the copy needs an R2 key of your own that reaches both buckets: no pipeline key does.
5. Merge, then run Terraform Plan with `environment=<env>` and `layer=<layer>`. It must show no changes. Only then delete the old state object.

To split one state across two environments (prod zones and dev zones that were in one `zones.tfvars`), copy the state to both keys before merging. Each copy then holds addresses that belong to the other environment, and its plan proposes destroying them. Before any apply, run Terraform State Forget on each copy to drop those addresses, and plan both to confirm no changes. Do the same for every layer whose keys are split.

**Removing a layer from a folder.** Deleting `<layer>.tfvars` stops the layer running there; it does not destroy anything, and nothing plans that state again. To remove the resources, empty the file's variables first (`waf_policies = {}`), run the apply workflow, then delete the file.

## Sequential Dependency Model (3-Tier Pipeline)

Infrastructure execution follows three deterministic tiers. Everything within a single tier runs concurrently, whilst each tier is planned and applied strictly after the preceding tier completes. A tier covers a layer wherever it runs, platform and environments alike: prod's and dev's `zones` both apply in Tier 2.

```
Tier 1: Platform Authorisation
└── account_governance                 (applied first and alone; establishes RBAC and scoped permissions)

Tier 2: Foundational Zones & Account Services
├── zones                              (provisions zone containers, rate plans, and baseline TLS posture)
├── bulk_redirects                     (account-scoped redirect lists and rules; independent of zones)
├── d1                                 (account-scoped databases and their migrations; required before workers)
├── device_posture                     (account-scoped posture checks and MDM/EDR integrations; required before zerotrust)
├── devices                            (account-scoped client settings, device profiles and split tunnels; independent of zones)
├── gateway                            (account-scoped SWG policies, TLS decryption settings, root CA, Zero Trust lists, DLP profiles, DNS locations)
├── lists                              (account-scoped IP, ASN, and hostname lists; required before WAF)
├── turnstile                          (account-scoped widgets; attached to no zone, so nothing waits on it)
├── ai_gateway                         (account-scoped AI gateways and routes; reached by URL, attached to no zone)
└── wan                                (account-scoped Magic WAN tunnels and static routes)

Tier 3: Zone-Dependent & Consumer Layers
├── certificates                       (resolves zone IDs, plan quota and setup type; orders and uploads edge certificates, issues Origin CA)
├── dns                                (resolves zone IDs via data source; creates DNS records)
├── load_balancing                     (resolves zone IDs; provisions origin pools and health monitors)
├── logpush                            (resolves zone IDs for zone-scoped jobs; pushes logs to a SIEM or storage)
├── notifications                      (resolves zone IDs a policy filters on; alert policies and webhook destinations)
├── origin_pulls                       (resolves zone IDs; enables Authenticated Origin Pulls and uploads client certificates)
├── pages                              (resolves zone IDs; writes the proxied CNAME behind each custom domain)
├── r2                                 (provisions buckets; binds custom domains to existing zones)
├── rules                              (resolves zone IDs; manages cache, transform, origin, redirect and configuration rules)
├── tunnels                            (resolves zone IDs; publishes tunnel hostnames as proxied CNAMEs)
├── waf                                (resolves zone IDs; consumes account lists created in Tier 2)
├── workers                            (resolves zone IDs and D1 names; binds script routes and custom domains; provisions KV and queues)
└── zerotrust                          (Access hostnames require valid, proxied DNS records)
```

Tier membership is derived directly from the Terraform source code - calling the `zone_base` module means Tier 2, resolving a zone with `data "cloudflare_zone"` means Tier 3 - except where the source cannot express the dependency at all. Those two layers declare their own tier in a `tier.tf` holding `locals { apply_tier = <n> }`, which `tf-matrix.sh` reads in preference to the derivation:
- **Tier 1 (`account_governance`):** Account-wide permissions and resource-group scopes. Every downstream token is evaluated against what this layer applies, so it runs on its own first. Declared in `tier.tf`, because the dependency is on Cloudflare's authorisation decision rather than on any Terraform attribute.
- **Tier 2 (`zones`, `ai_gateway`, `bulk_redirects`, `d1`, `device_posture`, `devices`, `gateway`, `lists`, `turnstile`, `wan`):** `zones` creates the zone containers at Cloudflare. The remaining layers touch no zones, so nothing waits on them. `lists` is deliberately placed in Tier 2 so that named lists exist before `waf` references them, `device_posture` so that a posture rule exists before a `zerotrust` Access policy requires it, and `d1` so that a database and its migrations exist before `workers` looks it up by name and deploys code against it.
- **Tier 3 (`certificates`, `dns`, `load_balancing`, `logpush`, `notifications`, `origin_pulls`, `pages`, `r2`, `rules`, `tunnels`, `waf`, `workers`, `zerotrust`):** These layers resolve zones dynamically via `data "cloudflare_zone"`, which fails at plan time until Tier 2 has created the zone. `tunnels` resolves one for the proxied CNAME behind each public hostname, `pages` one per zone a custom domain's `zone_key` names, `logpush` one for each zone-scoped job, and `notifications` one for each zone a policy filters on. `certificates` resolves one per zone it configures, and also reads the zone's custom certificate quota and DNS setup type from it. `origin_pulls` resolves one per zone it configures, and belongs behind `zones` for a second reason: the zone's SSL mode has to be `full` or `strict` before authenticating to the origin means anything. `zerotrust` is included here by declaration in its own `tier.tf`, because Access applications are addressed by hostname and require the corresponding zone and DNS record to exist, yet the layer never reads a zone for the derivation to find.

## Why split this way

**Account isolation over single-state monoliths.** One `provider "cloudflare"` block carries one API token, and Terraform cannot pass a dynamic provider alias into a `for_each` module block. Accounts cannot be `for_each` keys: each account requires its own run, with its own scoped token and isolated state key. This model guarantees blast-radius containment: a token compromised for one customer cannot reach another.

**Product isolation over combined states.** A WAF, DNS, or load balancer apply cannot propose destroying a zone, because zones are not in its state. Zone deletion is the most destructive failure mode in Cloudflare, as it immediately cascades to eliminate all DNS records. Splitting state also allows each layer's pipeline runner to hold a tightly scoped token: `waf` requires `Zone WAF:Edit` and `Zone:Read`, never `Zone:Edit`, plus `Account WAF:Edit` only where account-level WAF is enabled. The boundary is strictly enforced across roles: `account_governance` is the only layer whose credentials can grant administrative access, and `zerotrust` is the only layer that controls access behind Cloudflare Access. Neither holds zone-level modification rights.

**Zone as a `for_each` key, not a directory.** Maintaining a directory per account and zone would mean onboarding a zone requires adding duplicated `.tf` orchestrator files. A fleet-wide module version bump would touch hundreds of files. Environment folders hold only tfvars, never `.tf`, so they do not bring that back. Adding a zone here needs only a `zones.tfvars` entry in the environment that owns it; `zone_config.tfvars` overrides its baseline, and `dns.tfvars` holds its records.

**DNS separated from Zone lifecycle.** Zone lifecycle management (creation, rate plan subscription, TLS minimum versions, and security level) is separated from high-velocity DNS record management. Routine record changes cannot trigger zone-level recreation or setting drift, and teams managing DNS records do not require permissions to alter zone subscriptions or TLS settings.

## Layers do not read each other's state

The `certificates`, `dns`, `waf`, `load_balancing`, `logpush`, `notifications`, `origin_pulls`, `pages`, `r2`, `rules`, `tunnels`, and `workers` layers resolve a zone key to a zone ID using `data "cloudflare_zone"` filtered by name and account ID, rather than reading `terraform_remote_state`. State files remain completely decoupled: any layer can be applied, re-initialised, or migrated without affecting the others.

This design requires the Cloudflare API to be accessible at plan time for consumer layers, and plans will fail if the zone does not yet exist. Apply `zones` first; `certificates`, `dns`, `waf`, `load_balancing`, `logpush`, `notifications`, `origin_pulls`, `pages`, `r2`, `rules`, `tunnels`, and `workers` can then plan and apply concurrently.

`account_governance` queries the API to resolve role, permission group, and resource group names to IDs. `zerotrust` queries the account's existing Zero Trust organisation, to adopt its team name when `zero_trust_team_name` is unset and to refuse an unintended rename when it is set. `gateway` dynamically resolves Cloudflare's content categories, security categories, and application catalogues so that configuration files reference human-readable names like `"Microsoft 365"` rather than arbitrary IDs like `606`.

`wan`, `bulk_redirects`, `lists`, `turnstile`, `ai_gateway`, `device_posture`, and `devices` are completely account-scoped and contain no zone data sources.

### Reading a layer's outputs

Several hand-overs in this document are a layer output: `name_servers`, `device_posture_rule_ids`, `origin_trust_bundles`, `turnstile_sitekeys`, `pages_access_applications`, `ai_gateway_endpoints`. The pipeline exports none of them as an artifact - only `resource_tags`, for the tags job. `terraform apply` prints every root output under `Outputs:` at the end of the `Terraform apply` step of that layer's apply job, sensitive ones as `<sensitive>`, so that job log is where to read them. `terraform output` itself needs a directory initialised against the layer's state, which this repository only does inside the pipeline.

## Config precedence

Lowest precedence first:

1. `layers/<layer>/defaults.auto.tfvars`: platform baseline, auto-loaded from the layer's working directory. Customer-agnostic.
2. `local.auto.tfvars` in a layer directory: operator local experiments, for an offline plan in a scratch copy. Auto-loaded after `defaults.auto.tfvars`, because Terraform reads `*.auto.tfvars` files in lexical order, so it overrides the baseline. Strictly Gitignored.
3. `accounts/<account>/*.tfvars`, or `accounts/<account>/<env>/*.tfvars` plus the account's `account.tfvars` for an environment: passed explicitly with `-var-file` flags, which Terraform reads after every `*.auto.tfvars`, so they override both. That includes the guardrails: an `allow_*` variable set in an account's tfvars relaxes it for that account, so review such a change as a policy exception.

Terraform `-var-file` arguments do not merge maps across files: if two files define the same variable, the last file wins wholesale. Configuration within a folder is therefore partitioned by variable rather than by zone: `zones.tfvars` owns the zone inventory, `zone_config.tfvars` owns zone settings, `dns.tfvars` owns DNS records, and `waf.tfvars` owns firewall rules. No two files define the same top-level variable.

The helper script `.github/scripts/tf-varfiles.sh` verifies variable declarations dynamically, ensuring that only the relevant `.tfvars` files are passed to each layer. It also enforces the rule above: if two files passed to the same layer assign the same variable, it fails, and so do the plan and the `config guards` job in `ci.yml`, which checks every layer against every account folder and environment folder. The same job fails a tfvars file that no layer running in its folder claims, such as a `waf.tfvars` renamed to something else, or a `zone_config.tfvars` with no `zones.tfvars` beside it. A layer's `defaults.auto.tfvars` is not part of that check, because an account file overriding a platform default is intended.

## What is committed

Layer defaults are customer-agnostic. Account configuration files contain account IDs, domain names, IP address ranges, and routing topologies. This is operational configuration, not secret material, and this repository is protected by private repository access controls and RBAC.

The following secrets must never be committed to source control. The pipeline supplies them as environment variables at run time, from GitHub secrets - see [VARIABLES_AND_SECRETS.md](../VARIABLES_AND_SECRETS.md) for where each one is set:

```bash
export CLOUDFLARE_API_TOKEN="<per-account, per-layer scoped token>"
export AWS_ACCESS_KEY_ID="<R2 access key for state backend>"
export AWS_SECRET_ACCESS_KEY="<R2 secret key for state backend>"
export TF_VAR_identity_provider_secrets='{"entra_id":"<oauth_client_secret>"}'
export TF_VAR_wan_ipsec_tunnel_psks='{"london_primary":"<pre_shared_key>"}'
export TF_VAR_wan_bgp_md5_keys='{"<peering tunnel key>":"<md5_key>"}'
export TF_VAR_logpush_destination_secrets='{"audit_archive":"r2://<bucket>/audit/{DATE}?account-id=<id>&access-key-id=<key_id>&secret-access-key=<secret>"}'
export TF_VAR_logpush_ownership_challenges='{"primary_http_requests":"<challenge_token>"}'
export TF_VAR_device_posture_integration_secrets='{"intune":{"client_secret":"<entra_app_client_secret>"}}'
export TF_VAR_notification_webhook_secrets='{"noc_slack":{"url":"<chat_webhook_url>"},"ops_receiver":{"secret":"<cf_webhook_auth>"}}'
export TF_VAR_origin_pull_certificates='{"api_origin":{"certificate":"<client_certificate_pem>","private_key":"<private_key_pem>"}}'
export TF_VAR_pages_project_secrets='{"admin_portal":{"production":{"SESSION_SECRET":"<value>"}}}'
```

`.gitignore` enforces default-deny rules for `*.tfvars`, with explicit whitelisting for `layers/*/defaults.auto.tfvars`, `accounts/*/*.tfvars` and `accounts/*/*/*.tfvars`. It explicitly re-denies `**/terraform.tfvars`, `**/local.auto.tfvars`, and `**/*.local.tfvars`.

## Pipeline Execution & Layer Mapping

Terraform is executed strictly within GitHub Actions CI/CD pipelines and never on local developer or operator workstations. The project must never be initialised against its state backend or applied locally: credentials, scoped API tokens, and remote state keys reside exclusively within GitHub Environments protected by strict RBAC, mandatory reviews, and approval gates. (An offline plan of a scratch copy, with no backend and a dummy token, is how a contributor proves a guardrail - see [CONTRIBUTING.md](../CONTRIBUTING.md).)

Plans and applies are dispatched by hand from the Actions tab. When one runs:
1. `tf-matrix.sh` selects every run - an account, a scope (`platform` or an environment folder) and a layer whose tfvars sits in that folder - that the `account`, `environment` and `layer` inputs allow, the whole fleet by default, and sorts the layers into three apply tiers. (On a pull request, `ci.yml` uses the same script to pick runs from the changed files for its offline plan.)
2. The pipeline runner initialises the target layer dynamically using remote backend flags, without hardcoding bucket configurations into version control.
3. `tf-varfiles.sh` resolves and supplies the exact `-var-file` arguments declared for that layer, from that folder.
4. The plan runs in the scope's plan environment (`<account>-plan`, or `<account>-<env>-plan`) with a read-only token and is saved as an immutable plan artifact. A value-free summary of resource addresses and actions goes to the job summary.
5. Upon human approval in the scope's apply environment for that layer (`<account>-<layer>-apply`, or `<account>-<env>-<layer>-apply`), the apply workflow consumes the exact plan file produced in the planning stage.

In the rest of this document, `<account>-plan` and `<account>-<layer>-apply` name the environments of whichever scope the layer runs in: read them as `<account>-<env>-plan` and `<account>-<env>-<layer>-apply` for a layer in an environment folder.

### Layer Variable File Mapping

The pipeline maps variable files to layers dynamically. The table below lists the configuration files and sensitive environment variables consumed by each layer during automated execution. The files come from the folder the layer runs in, except `account.tfvars`, which always comes from the account folder. Only `account.tfvars` and the layer's own `<layer>.tfvars` are required: every other variable has a default, in the layer or its `defaults.auto.tfvars`, so a file a folder does not have is simply not passed. A layer that declares `zones` in a folder with no `zones.tfvars` is passed `-var=zones={}`.

| Layer                | `-var-file` Arguments                                                 | Sensitive Environment Variables                                                                                               |
| ----------------------| -----------------------------------------------------------------------| -------------------------------------------------------------------------------------------------------------------------------|
| `account_governance` | `account.tfvars`, `account_governance.tfvars`                         | None                                                                                                                          |
| `ai_gateway`         | `account.tfvars`, `ai_gateway.tfvars`                                 | None (BYOK provider keys live in Secrets Store and are added outside Terraform)                                               |
| `bulk_redirects`     | `account.tfvars`, `zones.tfvars`, `bulk_redirects.tfvars`             | None                                                                                                                          |
| `certificates`       | `account.tfvars`, `zones.tfvars`, `certificates.tfvars`               | `TF_VAR_custom_certificates` (from the `<account>-plan` environment; only where a zone uploads a custom certificate)          |
| `d1`                 | `account.tfvars`, `d1.tfvars`, `tags.tfvars`                          | None                                                                                                                          |
| `device_posture`     | `account.tfvars`, `device_posture.tfvars`                             | `TF_VAR_device_posture_integration_secrets` (from the `<account>-plan` environment)                                           |
| `devices`            | `account.tfvars`, `devices.tfvars`                                    | None                                                                                                                          |
| `dns`                | `account.tfvars`, `zones.tfvars`, `dns.tfvars`                        | None                                                                                                                          |
| `gateway`            | `account.tfvars`, `gateway.tfvars`                                    | None                                                                                                                          |
| `lists`              | `account.tfvars`, `lists.tfvars`                                      | None                                                                                                                          |
| `load_balancing`     | `account.tfvars`, `zones.tfvars`, `load_balancing.tfvars`             | None                                                                                                                          |
| `logpush`            | `account.tfvars`, `zones.tfvars`, `logpush.tfvars`                    | `TF_VAR_logpush_destination_secrets`, `TF_VAR_logpush_ownership_challenges` (from the `<account>-plan` environment)           |
| `notifications`      | `account.tfvars`, `zones.tfvars`, `notifications.tfvars`              | `TF_VAR_notification_webhook_secrets` (from the `<account>-plan` environment; only where a webhook URL is a credential or carries a `cf-webhook-auth` secret) |
| `origin_pulls`       | `account.tfvars`, `zones.tfvars`, `origin_pulls.tfvars`               | `TF_VAR_origin_pull_certificates` (from the `<account>-plan` environment; only where a zone uploads a certificate of its own) |
| `pages`              | `account.tfvars`, `zones.tfvars`, `pages.tfvars`                      | `TF_VAR_pages_project_secrets` (from the `<account>-plan` environment; only where a project lists `secret_names`)             |
| `r2`                 | `account.tfvars`, `zones.tfvars`, `r2.tfvars`, `tags.tfvars`          | None                                                                                                                          |
| `rules`              | `account.tfvars`, `zones.tfvars`, `rules.tfvars`                      | None                                                                                                                          |
| `tunnels`            | `account.tfvars`, `zones.tfvars`, `tunnels.tfvars`                    | None (no tunnel secret is sent and no connector token is read)                                                                |
| `turnstile`          | `account.tfvars`, `turnstile.tfvars`                                  | None (Cloudflare issues the widget secret, and it lands in this layer's state)                                                |
| `waf`                | `account.tfvars`, `zones.tfvars`, `waf.tfvars`                        | None                                                                                                                          |
| `wan`                | `account.tfvars`, `wan.tfvars`                                        | `TF_VAR_wan_ipsec_tunnel_psks`, `TF_VAR_wan_bgp_md5_keys` (from the `<account>-plan` environment; only when set)             |
| `workers`            | `account.tfvars`, `zones.tfvars`, `d1.tfvars`, `workers.tfvars`, `tags.tfvars` | None (Worker secrets use Secrets Store)                                                                                       |
| `zerotrust`          | `account.tfvars`, `zerotrust.tfvars`, `tags.tfvars`                   | `TF_VAR_identity_provider_secrets` (from the `<account>-plan` environment; must be set, `{}` only if no OAuth-type provider is declared) |
| `zones`              | `account.tfvars`, `zones.tfvars`, `zone_config.tfvars`, `tags.tfvars` | None                                                                                                                          |

Like `zones.tfvars`, `tags.tfvars` reaches several layers, those of them that run in its folder: it assigns `resource_tags`, which `zones`, `zerotrust`, `r2`, `workers` and `d1` each declare and each read their own section of. `d1.tfvars` works the same way as `zones.tfvars`: it is the D1 inventory, the `d1` layer creates what it lists, and `workers` resolves a binding's key against it by name - so it must assign `d1_databases` and nothing else, or it stops reaching `workers`. The layers resolve and output the tags; a pipeline job writes them after apply, because the provider has no tagging resource yet. See [Resource tags](../.github/workflows/README.md#resource-tags).

### Remote state

State is stored in Cloudflare R2 using the S3-compatible backend.

The backend configuration block is committed commented out so that automated CI jobs can validate and plan offline (`terraform init -backend=false`, or a plain `init` onto the local backend) without cloud credentials. In deployment pipelines, `_terraform-run.yml` writes the fixed backend settings to a `backend.generated.tf` that is never committed, and passes the account-specific parts at init:

```bash
terraform init -reconfigure \
  -backend-config="bucket=<state-bucket>" \
  -backend-config="key=account_a/prod/zones.tfstate" \
  -backend-config="endpoints={s3=\"https://<state-account-id>.r2.cloudflarestorage.com\"}"
```

**State Locking:** Because R2 does not provide a DynamoDB lock table alternative, concurrent applies against the same state key can cause state corruption. Setting `use_lockfile = true` enables native S3 conditional writes, which R2 supports.

This feature requires Terraform 1.11.0 or newer. Every layer enforces `required_version = ">= 1.12.0"`, which covers it: the floor is 1.12 because the modules rely on `||` and `&&` short-circuiting. Either way, an older Terraform cannot silently run an unlocked apply. The CI/CD pipeline pins Terraform 1.14.6.

The key is `<account>/<layer>.tfstate` for a layer in the account folder and `<account>/<env>/<layer>.tfstate` for one in an environment folder. The bucket is the scope's own, `<TF_BACKEND_BUCKET_PREFIX>-<account>-<scope>`, or the single shared `TF_BACKEND_BUCKET`. Pipeline concurrency groups serialise runs per state key as an additional safeguard.

## Referring to other resources

Resources reference each other by logical key, never by physical Cloudflare ID. A WAF policy specifies `zone_key = "primary"`, which the layer resolves to a zone ID. Logical keys represent permanent identity: renaming a key causes Terraform to destroy and recreate the underlying resource.

Keys are scoped locally to each folder: `primary` in `account_a/prod` is completely independent of `primary` in `account_a/dev` and of `primary` in `account_b/prod`. A layer cannot reference a key declared in another folder.

`preflight.tf` in each layer, together with variable validations and module preconditions, enforces guardrails at plan time. A check that expresses a policy rather than a structural fault usually has an `allow_*` switch in the layer's defaults. A selection of what fails the plan - each layer's section below has the rest:
- Every layer: a key reference - `zone_key`, `tunnel_key`, `member_keys`, `policy_keys` and the like - that names nothing, with an explicit error.
- `zones`: a `zone_config` entry referencing an undeclared zone.
- `account_governance`: an unknown role, permission group or resource group name; a restricted role; a member email outside `allowed_email_domains`.
- `zerotrust`: an unintended team-name change; an Access policy using a restricted decision (`bypass`); an `include` rule admitting an email outside `allowed_email_domains`; an OAuth identity provider without its secret, or a secret with no provider.
- `device_posture`: a firewall check that passes a disabled firewall, a binary check with no signing thumbprint, a posture result that expires in less than twice its polling period, or a service provider integration missing a setting or its credential.
- `devices`: a split tunnel exclusion broader than a /8 of routable space, an include-mode split tunnel with nothing in it, an entry that is neither or both of an address and a host, a client mode outside `allowed_device_service_modes`, a custom profile that matches every device, two custom profiles sharing a precedence, or device settings with a switch left unstated.
- `gateway`: a category, application or application type name that does not resolve; a custom policy in the reserved precedence band; two policies sharing a precedence; an HTTP rule while TLS decryption is off or unmanaged; a list, DLP profile or DNS location key that is not defined; a list whose type does not suit its selector; a DLP pattern that matches the empty string; a DNS location endpoint open to any source.
- `waf` and `rules`: two policies for the same zone; an unknown baseline name or a baseline missing its input; managed rulesets or bot traffic below the zone tier they need; a `cf.bot_management.*` rule without `bot_management_enabled`; a cache rule that could cache a personalised response.
- `load_balancing`, `pages`, `r2`, `tunnels`, `workers`: a hostname outside the zone its `zone_key` names.
- `r2`: public `.r2.dev` access, wildcard CORS, or a bucket-wide deleting lifecycle rule.
- `workers`: a queue that dead letters into itself; a queue with no consumer, or a consumer with no dead letter queue; a D1 binding to a database the `d1` layer has not created; a `secret_text` binding; a Worker with no compatibility date or with observability off.
- `d1`: a database in a `jurisdiction` with read replication on, or an existing database adopted under a different jurisdiction from the one declared.
- `wan`: a static route to an unmanaged tunnel or next hop, a prefix reachable over one tunnel, a public or default route, or a tunnel with health checks off.
- `tunnels`: a route naming an undeclared tunnel, a public or default private network route, or an origin with TLS verification off.
- `logpush`: a zone-scoped job on a zone below Enterprise, a dataset pushed from the wrong scope, or a credential committed in a Logpush destination.
- `notifications`: a policy with no destination, an unknown alert type or filter name, a zone ID in `filters`, a credential-shaped webhook URL committed to the account tree, a plain `http://` webhook, or a recipient outside `allowed_email_domains`.

---

## Zones

The `zones` layer manages zone lifecycle, rate plan subscriptions, TLS posture, zone settings and, where a zone or the account asks for it, bot management. Adding a zone needs only a `zones.tfvars` entry in its environment folder: with no `zone_config` entry it gets the platform baseline, and its records go in `dns.tfvars`.

```hcl
# accounts/account_a/prod/zones.tfvars
zones = {
  primary = {
    domain_name = "example.com"
    zone_tier   = "business"
  }
  internal = {
    domain_name = "example.net"
  }
}
```

```hcl
# accounts/account_a/prod/zone_config.tfvars
zone_config = {
  primary = {
    ssl_mode         = "strict"
    min_tls_version  = "1.2"
    always_use_https = "on"
    zone_settings    = { security_level = "high" }
  }
}
```

A `zone_config` entry may also set `zone_type` (`full`, `partial`, `secondary` or `internal`), `paused`, `tls_1_3`, `dnssec`, `manage_subscription` and `bot_management`. Any other zone setting goes in `zone_settings` as `setting_id = value`, merged over `default_zone_settings`; the dedicated fields above win over a `zone_settings` key of the same name. Every zone also gets `zone_base`'s own baseline: `automatic_https_rewrites`, `opportunistic_encryption`, `browser_check` and `http3` on. A zone's `bot_management` block replaces `default_bot_management` wholesale rather than merging with it, and a field the zone's `zone_tier` does not support fails the plan.

Removing a setting or a `bot_management` block does not revert it. Neither has a delete operation at Cloudflare, so the planned destroy only drops it from state, and the last applied value stays live on the zone - see the [Notes](../.github/workflows/README.md#notes) on planned destroys.

A new zone stays `pending` until the registrar points at the nameservers in this layer's `name_servers` output.

### DNSSEC

`zone_config.<key>.dnssec = true` signs a zone with DNSSEC, Cloudflare holding the keys. It is off by default (`default_dnssec = false`) because not every zone can take it: it needs `zone_type` `full` or `secondary` (anything else fails the plan), and it only protects the zone once the registrar publishes the DS record. `dnssec` is its own field rather than a `zone_settings` key, because DNSSEC has its own API; a `dnssec` key in `zone_settings` fails the plan.

```hcl
# accounts/account_a/prod/zone_config.tfvars
zone_config = {
  primary = {
    dnssec = true
  }
}
```

1. Apply. The layer's `dnssec` output gives each signed zone's DS record, as the full `ds` string and as its parts (key tag, algorithm, digest type, digest).
2. Publish it at the registrar. Cloudflare Registrar does this itself.
3. Until the registrar publishes it, Cloudflare reports the zone as `pending`, and every plan shows an update from `pending` to `active` ([terraform-provider-cloudflare #7467](https://github.com/cloudflare/terraform-provider-cloudflare/issues/7467)). The update is harmless. A zone that keeps showing it is a zone whose DS record is not yet published.

`false` means unmanaged, not disabled: DNSSEC turned on outside Terraform is left alone. **Switching a zone from `true` back to `false` disables DNSSEC at Cloudflare.** If the DS record is still at the registrar, validating resolvers then reject every answer for the zone, and it stops resolving for most users. Remove the DS record at the registrar first, wait out the parent zone's DS TTL, and only then set `dnssec = false`. The same applies to flipping `default_dnssec` while zones rely on it.

`zone_config.<key>.dns_records` still exists, from before DNS moved to its own layer: records declared there are created by the `zones` layer, in its state. Keep each zone's records in exactly one layer; new records belong in `dns.tfvars`.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `default_ssl_mode` | `"strict"` | Requires valid SSL certificates on origins. Prevents interception between Cloudflare edge and origin. |
| `default_min_tls_version` | `"1.2"` | Rejects legacy TLS 1.0 and 1.1 connections edge-wide. |
| `default_tls_1_3` | `"on"` | Enables TLS 1.3 without 0-RTT by default (0-RTT requires idempotent origins). |
| `default_always_use_https` | `"on"` | Automatically redirects HTTP requests to HTTPS with a 301 redirect. |
| `default_dnssec` | `false` | DNSSEC is managed only for zones that set `zone_config.<key>.dnssec = true`. Not every zone can be signed, so this stays off fleet-wide. See [DNSSEC](#dnssec). |
| `default_zone_settings` | `{ security_level = "medium" }` | Settings every zone gets, beneath its own `zone_settings`. |
| `default_zone_tier` | `"free"` | The plan assumed for a zone with no `zone_tier`. It decides which bot management fields are allowed, and is the plan bought when a subscription is managed. |
| `default_bot_management` | `null` | No bot management resource is created, and the zone's current bot settings are left alone, unless a zone sets `bot_management`. |
| `manage_zone_subscriptions` | `false` | Billing safeguard. When false, Terraform does not change a zone's rate plan; a zone can override it with `zone_config.<key>.manage_subscription`. When on, `zone_tier` is the plan bought, the plan shows a `BILLING` warning rather than failing, and the run needs Billing Read and Write - on a separate token, per the layer's `providers.tf`. |
| `default_subscription_frequency` | `"monthly"` | Billing frequency for a managed subscription: `weekly`, `monthly`, `quarterly` or `yearly`. Ignored unless the subscription is managed. |

---

## DNS

The `dns` layer manages DNS records independently of zone containers. Isolating DNS records into its own layer prevents routine record updates from introducing drift or risk to zone settings.

```hcl
# accounts/account_a/prod/dns.tfvars
dns_config = {
  primary = {
    dns_records = [
      { name = "@", type = "A", content = "203.0.113.10", ttl = 1, proxied = true },
      { name = "www", type = "CNAME", content = "example.com", ttl = 1, proxied = true },
      { name = "@", type = "MX", content = "mail.example.com", ttl = 3600, priority = 10 },
      { name = "@", type = "TXT", content = "v=spf1 include:_spf.example.com -all", ttl = 3600 },
      { name = "_dmarc", type = "TXT", content = "v=DMARC1; p=reject; rua=mailto:dmarc@example.com", ttl = 3600 },
    ]
  }
}
```

### Key Considerations
- `dns_config` is keyed by the zone keys in `zones.tfvars`; an unknown key fails the plan. Only zones with at least one record are looked up.
- `proxied = true` requires `ttl = 1` (automatic TTL). Proxying is supported only on `A`, `AAAA`, and `CNAME` records. Otherwise `ttl` is `1` or 30 to 86400 seconds, and `MX`, `SRV` and `URI` records need a `priority`. A record may also carry a `comment` and `tags`.
- Names can be specified as `"@"`, relative (`"www"`), or fully qualified (`"www.example.com"`). The module normalises them automatically. Declaring both relative and fully qualified variations of the same record causes a plan validation failure.
- A record is identified by its type, fully qualified name and content, so reordering the list changes nothing. Changing any of those three plans a destroy and a create rather than an in-place update.
- Records another layer or Cloudflare writes are not declared in `dns.tfvars`: the CNAMEs `tunnels` and `pages` create for published hostnames and custom domains, and the records Cloudflare manages for R2 and Worker custom domains. The DNS module manages only declared records and will not prune unmanaged ones.

---

## WAF Baseline

The `waf` layer manages custom firewall rules, rate limiting, managed rulesets and per-category bot traffic rules, one `waf_policies` entry per zone. Operators select baseline security policies by name rather than writing complex wirefilter expressions manually.

```hcl
# accounts/account_a/prod/waf.tfvars
waf_trusted_ip_ranges = ["203.0.113.0/24"] # block_admin_from_untrusted needs it

waf_policies = {
  primary = {
    zone_key              = "primary"
    baseline_custom_rules = ["block_admin_from_untrusted", "block_known_exploit_paths"]
    baseline_rate_limits  = ["auth_brute_force", "api_general"]
  }
}
```

The baseline catalogue is defined in `layers/waf/locals.waf.tf` and parameterised via variables: `waf_trusted_ip_ranges`, `waf_admin_paths`, `waf_blocked_countries` and `waf_ip_blocklist_name` for the custom rules, and `waf_managed_rules_action`, `waf_owasp_paranoia_level`, `waf_owasp_score_threshold` and `waf_owasp_action` for the managed rulesets, and `waf_html_submission_paths`, `waf_html_submission_methods` and `waf_html_submission_skip_rule_ids` for the managed exceptions. Beyond the catalogue, a policy takes the tenant's own `custom_block_rules`, `rate_limiting_rules` and `managed_exceptions`, and raw `managed_rulesets` IDs. An unknown baseline name fails the plan.

### Custom rules

| Name | Action | Requires |
|---|---|---|
| `block_admin_from_untrusted` | `block` | `waf_trusted_ip_ranges` |
| `geoblock_countries` | `block` | `waf_blocked_countries` |
| `block_listed_ips` | `block` | `waf_ip_blocklist_name` - the `name` of a list the `lists` layer creates |
| `block_known_exploit_paths` | `block` | None |
| `challenge_undisclosed_bots` | `managed_challenge` | `waf_trusted_ip_ranges`, an `enterprise` zone, and `bot_management_enabled = true` on the policy: challenges bot score 1-29 that is not a verified bot. Without either, the plan fails. |
| `log_trusted_admin_access` | `log` | `waf_trusted_ip_ranges` |
| `block_disallowed_methods` | `block` | None. Blocks `TRACE`, `TRACK` and `DEBUG`. |
| `block_attack_score` | `block` | A `business` zone or above: blocks WAF attack score class `attack` (score 1-20). Below that tier the plan fails. |

`waf_admin_paths` defaults to eight paths, `/user/login`, `/user/password` and `/user/register` among them, so `block_admin_from_untrusted` blocks those login pages for every address outside `waf_trusted_ip_ranges`. Trim the list where that is wrong for a site.

**Bot Management.** Bot Management is an add-on to an Enterprise plan, so `zone_tier` cannot show whether a zone has it, and Cloudflare rejects the whole ruleset at apply on a zone without it. A policy therefore opts in with `bot_management_enabled = true` (default `false`) once the add-on is confirmed. Any rule in a policy without it that reads a `cf.bot_management.*` field fails the plan: a baseline (today only `challenge_undisclosed_bots`), or a tenant `custom_block_rules`, `rate_limiting_rules` or `managed_exceptions` entry. Account-level rules use `account_waf.bot_management_enabled` instead.

### Rate limits

All four count over a 60-second window, per client IP per data centre.

| Name | Mitigation | Notes |
|---|---|---|
| `auth_brute_force` | `block` | 20 requests to a path containing `/login` or `/auth`; blocks for 600 seconds. |
| `api_general` | `managed_challenge` | 600 requests under `/api/`; challenges for 60 seconds. |
| `origin_error_shield` | `block` | 50 origin responses of 500 or above, `/healthz` excluded; blocks for 60 seconds. |
| `observe_only` | `log` | 1000 requests, `/healthz` excluded. Measures traffic before enforcement. The module forces `mitigation_timeout = 0` for every `log` rate limit. |

### Managed rulesets and bot traffic

`baseline_managed_rulesets` selects `cloudflare_managed` and `owasp_core` into the `http_request_firewall_managed` phase. A zone below `managed_rules_min_tier` - `pro` in the platform defaults, Cloudflare's published floor for both rulesets - fails the plan. Cloudflare deploys a managed entry point on every paid zone when it is created, and the `import` block in `layers/waf/imports.tf` adopts it automatically.

`bot_traffic` sets an action - `allow`, `log`, `managed_challenge`, `js_challenge`, `challenge` or `block` - for verified bots in Cloudflare's `search`, `agent` and `training` categories, with per-category `category_overrides`. A bot that does not declare itself has no category and is unaffected. A zone below `bot_traffic_min_tier` (`pro`) fails the plan. Zone-wide Bot Fight Mode and bot management settings, `ai_bots_protection` included, belong to the `zones` layer.

### Managed exceptions

An exception turns off specific managed rules for narrowly scoped traffic, such as a route that accepts HTML by design, while every other managed rule keeps running. Exceptions are skip rules placed at the top of the `http_request_firewall_managed` entry point, ahead of the execute rules. A skip in `custom_block_rules` cannot do this: Cloudflare only accepts a skip naming individual rulesets or rules in the phase that executes them, so from the custom phase the only option is `skip.phases`, which drops every managed ruleset at once.

```hcl
# accounts/account_a/prod/waf.tfvars
waf_html_submission_paths = [
  "/templates/new",
  "/templates/[0-9]+",
]

waf_policies = {
  primary = {
    zone_key                  = "primary"
    baseline_managed_rulesets = ["cloudflare_managed", "owasp_core"]
    baseline_managed_exceptions = {
      html_submission = { hostnames = ["app.example.com"] }
    }
  }
}
```

| Name | Matches | Skips |
|---|---|---|
| `html_submission` | A `waf_html_submission_methods` request (`POST` by default) to a `waf_html_submission_paths` route on the listed `hostnames` | The OWASP anomaly verdict, and the Cloudflare Managed rules in `waf_html_submission_skip_rule_ids`. The rest of the Cloudflare Managed Ruleset, SQLi and RCE rules included, still runs. |

The routes are application-specific, so `waf_html_submission_paths` has no platform default and is set per account. Each entry is a regular expression anchored at both ends, so it matches one route shape; anything in front of the route, such as a version or locale prefix, has to be part of the pattern.

`hostnames` is required and should only name hosts behind Cloudflare Access: the exception relies on Access, not the WAF, to keep anonymous traffic away from these routes. An exception only skips rulesets its own policy executes, and one left with nothing to skip fails the plan. Exceptions are always logged, so they show in Security Events.

`waf_html_submission_skip_rule_ids` starts empty, so out of the box the exception only skips the OWASP verdict. Add a Cloudflare Managed rule to it when Security Events shows it blocking a legitimate submission, taking the Rule ID from the event. Rule IDs are the same in every account, so the list can live in `layers/waf/defaults.auto.tfvars` or per account. Cloudflare keeps adding signatures, so expect to append to it over time. Do not widen the exception to a whole hostname.

**Automatic Colocation Characteristic:** Cloudflare tracks zone-level rate limits per data centre colocation, rejecting rate limiting rules that omit `cf.colo.id` (API error 20155). The layer automatically appends `cf.colo.id` to all rate limiting rules, eliminating manual configuration errors.

**Rule Evaluation Order:** the custom ruleset runs `bot_traffic` rules first, then the baseline, then the tenant's `custom_block_rules`, so a tenant rule - a skip included - cannot undo a baseline block that has already matched. Two exceptions: a `bot_traffic` `allow` is written as a skip of the rest of the custom ruleset, so matching bots are exempt from the baseline custom rules; and a tenant skip using `skip.phases` can skip the rate limiting and managed phases, where the baseline rate limits and managed rulesets run. Managed exceptions sit in the managed phase itself, ahead of the managed rulesets.

**Validation Guardrails:** A baseline rule selected without its input fails the plan: `waf_trusted_ip_ranges`, `waf_blocked_countries` or `waf_ip_blocklist_name`, per the table above. For example, enabling `block_admin_from_untrusted` with an empty `waf_trusted_ip_ranges` would generate a rule blocking all admin access globally, including internal operations. `waf_admin_paths` is not checked, so keep it non-empty: empty, the admin rules produce an expression Cloudflare rejects at apply. A rule reading `cf.bot_management.*` without `bot_management_enabled` fails the plan too, as above.

### Account-level WAF

On an Enterprise account with the account-level WAF entitlement, the baseline can be enforced once for every Enterprise zone instead of being copied into each zone's policy. The layer then also writes an account custom ruleset, executed from the account's `http_request_firewall_custom` entry point, and the account's `http_request_firewall_managed` entry point. Not every Enterprise account has the entitlement, so it is off unless `account_waf_enabled = true`, and Cloudflare only rejects an unentitled account at apply, not at plan.

```hcl
# accounts/<account>/waf.tfvars - the account folder: the account-level WAF exists once per account
account_waf_enabled = true

account_waf = {
  zone_keys = [] # empty = every Enterprise zone in the account, managed here or not
  custom_rules = [
    { name = "Block legacy XML-RPC endpoint", expression = "http.request.uri.path eq \"/xmlrpc.php\"" },
  ]
}
```

The rules come from the same catalogue as the zone policies. `account_waf_baseline_custom_rules` and `account_waf_baseline_managed_rulesets` hold the platform selection in `layers/waf/defaults.auto.tfvars`: `block_known_exploit_paths`, `block_disallowed_methods` and `block_attack_score`, and `cloudflare_managed` and `owasp_core` tuned by the same `waf_owasp_*` and `waf_managed_rules_action` settings. An account that sets either list replaces it. `account_waf` adds the scope, the tenant's own `custom_rules`, `managed_rulesets` and `managed_exceptions`, and `bot_management_enabled`, which account-level rules reading `cf.bot_management.*` need just as zone policies do.

- **One folder per account.** The account entry points exist once per account, so set `account_waf_enabled` in one folder only. In the account folder there is no zone inventory, so `zone_keys` must stay empty, and the double-execution warning below cannot see the zone policies in the environment folders. To list zones, enable it instead in the one environment folder that owns them.
- **Enterprise zones only.** Cloudflare requires every account-level execute rule to end with `and cf.zone.plan eq "ENT"`, and the module always writes it. A zone in `account_waf.zone_keys` whose `zone_tier` is not `enterprise` fails the plan, because it would be listed as covered while getting nothing.
- **Evaluation order.** The account entry point in a phase runs before the zone's. A zone's exceptions and skips do not reach account-level rules: turn an account-level managed rule off for some traffic with `account_waf.managed_exceptions`.
- **Double execution.** A zone policy that still executes a managed ruleset the account level runs on the same zone evaluates it twice. The plan warns; drop the ruleset from the zone policy.
- **Existing entry points.** An account entry point created in the dashboard is imported by `layers/waf/imports.tf` and its rules replaced on the first apply. Review the plan before applying.
- **Token.** The `terraform-waf-apply` token needs `Account WAF Write` as well as its zone permission. Re-issue it with `ACCOUNT_WAF=1 ONLY_TOKEN=terraform-waf-apply .github/scripts/bootstrap-account-tokens.sh` before enabling.
- **Disabling** destroys the account-level rulesets on the next apply. Zone policies are not affected.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `waf_trusted_ip_ranges` | `[]` | Must be set before selecting any rule that reads it. |
| `waf_blocked_countries` | Platform list (18 codes, reviewed November 2026) | Set in `layers/waf/defaults.auto.tfvars`; the variable's own default is `[]`. Blocks nothing until a policy selects `geoblock_countries`. An account list replaces it. |
| `waf_ip_blocklist_name` | `null` | Must be set before selecting `block_listed_ips`. |
| `waf_html_submission_paths` | `[]` | Must be set before selecting `html_submission`. |
| `waf_html_submission_methods` | `["POST"]` | Methods `html_submission` covers. Add `PUT` or `PATCH` for routes that take them. |
| `waf_html_submission_skip_rule_ids` | `[]` | Cloudflare Managed rules `html_submission` skips. Append from Security Events. |
| `default_zone_tier` | `"free"` | The plan assumed for a zone with no `zone_tier` in `zones.tfvars`, for the two tier gates below. |
| `managed_rules_min_tier` | `"pro"` | Minimum zone plan for managed rulesets. |
| `bot_traffic_min_tier` | `"pro"` | Minimum zone plan for `bot_traffic`. |
| `waf_owasp_paranoia_level` | `1` | OWASP rules above this paranoia level are disabled. |
| `waf_owasp_score_threshold` | `40` | OWASP anomaly score that triggers the action. |
| `waf_managed_rules_action`, `waf_owasp_action` | `null` | Leaves each ruleset's rules on the action Cloudflare ships. |
| `account_waf_enabled` | `false` | Deploys the account-level WAF rulesets. Needs the account-level WAF entitlement. |
| `account_waf_baseline_custom_rules` | `block_known_exploit_paths`, `block_disallowed_methods`, `block_attack_score` | Set in `layers/waf/defaults.auto.tfvars`. Read only when enabled. |
| `account_waf_baseline_managed_rulesets` | `cloudflare_managed`, `owasp_core` | Set in `layers/waf/defaults.auto.tfvars`. Read only when enabled. |

---

## Account Governance

The `account_governance` layer manages account-level membership, user groups, and role-based access control (RBAC). Changes here affect who can access the Cloudflare dashboard.

```hcl
account_members = {
  dns_operator = { email = "dns.operator@example.com" }
}

user_groups = {
  dns_operators = {
    name        = "DNS Operators"
    member_keys = ["dns_operator"]
    policies = [
      { permission_group_names = ["DNS Write", "Zone Read"] },
    ]
  }
}
```

Role, permission group, and resource group IDs are account-specific. The layer dynamically resolves human-readable names to IDs at plan time (`permission_lookup.tf`). An unknown role or resource group name fails the plan and lists the names the account has; an unknown permission group name fails the plan and points at the dashboard catalogue. Where a name is ambiguous, `role_ids`, `permission_group_ids` and `resource_group_ids` take the ID instead, merged with the names.

- A policy is `access = "allow"` by default; `"deny"` is supported, and Cloudflare evaluates deny first. A policy that names no resource group covers the whole account, which needs exactly one account-scoped resource group to resolve.
- Deleting a member revokes their access on the next apply, and changing an email revokes the old address and sends a fresh invitation. An invitee shows as pending in the `member_statuses` output until they accept.
- Renaming a group's `name` recreates the group, and its members lose its permissions until the new one exists.
- `member_ids` adds people managed outside Terraform to a group. This layer never revokes them.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `default_role_names` | `["Minimal Account Access"]` | Members that set no `role_names` receive these roles, in addition to any `role_ids`. Permissions are then granted predictably through user groups. |
| `restricted_role_names` | `["Super Administrator - All Privileges"]` | Fails the plan if a member is given this role, by name or ID. Granting Super Administrator requires an explicit exception. User group policies are not checked against it. |
| `allowed_email_domains` | `[]` (any) | Restricts member invitations to corporate email domains, matched exactly on the part after `@`, so each subdomain needs its own entry. Mistyped external addresses fail at plan time. |

### Out of Scope
- **API Tokens:** API tokens represent credentials and must never enter Terraform state.
- **Account Resource:** The layer manages memberships and groups, but does not own the account resource itself.

---

## R2

The `r2` layer provisions object storage buckets, CORS configurations, lifecycle rules, object retention locks, and custom domains.

```hcl
r2_buckets = {
  public_assets = {
    name = "account-a-public-assets"

    cors_rules = [
      {
        allowed_origins = ["https://app.example.com"]
        allowed_methods = ["GET", "HEAD"]
        max_age_seconds = 3600
      },
    ]

    lifecycle_rules = [
      { id = "expire-raw", prefix = "raw/", delete_objects_after_days = 30 },
    ]

    custom_domains = [
      { zone_key = "primary", hostname = "assets.example.com" },
    ]
  }
}
```

A bucket that declares `lifecycle_rules` replaces `default_lifecycle_rules` rather than adding to it, so the example above loses the default rule that aborts incomplete multipart uploads after 7 days. Declare that rule again alongside your own, as `accounts/account_a/prod/r2.tfvars` does, or set `lifecycle_rules = []` to opt out deliberately.

The lifecycle and lock resources own each bucket's whole rule list, and every bucket declares its `r2.dev` setting, so a rule added or a switch flipped in the dashboard is reverted on the next apply. Each lock rule sets exactly one of `retain_for_days`, `retain_until_date` or `retain_indefinitely`.

### Provider 5.x Native Resources
Older Cloudflare Terraform patterns used the AWS provider for R2 bucket lifecycles and CORS. This layer relies exclusively on native Cloudflare provider resources: `cloudflare_r2_bucket`, `cloudflare_r2_bucket_cors`, `cloudflare_r2_bucket_lifecycle`, `cloudflare_r2_bucket_lock`, `cloudflare_r2_managed_domain` and `cloudflare_r2_custom_domain`. The layer needs no S3 access key of its own; the only R2 S3 key in the pipeline is the bucket-scoped key for the state backend.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `allow_public_r2_dev_domains` | `false` | Fails the plan if a bucket requests an unauthenticated, uncached `pub-<hash>.r2.dev` public URL. Public assets should be served via `custom_domains` behind Cloudflare cache and WAF. |
| `allow_wildcard_cors_origins` | `false` | Fails the plan if any CORS rule's `allowed_origins` contains `"*"`, preventing unauthorised cross-origin data exposure. |
| `allow_bucket_wide_object_expiry` | `false` | Fails the plan if an enabled lifecycle rule that deletes objects has an empty or omitted prefix, preventing accidental bucket-wide object deletion. Multipart aborts and storage class transitions may use an empty prefix. |
| `default_custom_domain_min_tls` | `"1.2"` | Minimum TLS for a custom domain that sets no `min_tls` of its own. A default, not a floor: a domain can still set a lower one. |
| `default_lifecycle_rules` | abort incomplete multipart uploads after 7 days | Applied to every bucket that declares no `lifecycle_rules`. |
| `default_storage_class` | `"Standard"` | For a bucket that states none. `default_bucket_location` and `default_jurisdiction` are `null`, leaving both to Cloudflare. |

The plan also fails for a custom domain outside its zone, a bucket name or custom domain hostname used twice, a deleting lifecycle rule that overlaps a lock prefix, and an Infrequent Access transition on a bucket already in that class.

---

## Zero Trust

The `zerotrust` layer manages Cloudflare Access: the Zero Trust organisation (team name, plus the account-wide session, seat and dashboard-lock settings), identity providers, service tokens, access groups, reusable access policies and access applications.

```hcl
identity_providers = {
  entra_id = {
    name   = "Entra ID"
    type   = "azureAD"
    config = { client_id = "<application id>", directory_id = "<tenant id>", support_groups = true }
  }
}

access_groups = {
  platform_engineers = {
    name = "Platform Engineers"
    include = {
      entra_groups = [
        { identity_provider_key = "entra_id", group_id = "<entra_group_object_id>" },
      ]
    }
  }
}

access_policies = {
  platform_engineers_mfa = {
    name     = "Platform Engineers with MFA"
    decision = "allow"
    include  = { group_keys = ["platform_engineers"] }
    require  = { auth_methods = ["mfa"] }
  }
}

access_applications = {
  grafana = {
    name        = "Grafana"
    domain      = "grafana.example.com"
    policy_keys = ["platform_engineers_mfa"]
  }
}
```

An Entra group rule matches nobody unless its identity provider sets `support_groups = true`.

### Team Name Management
A Cloudflare Zero Trust organisation must exist before Access resources can be provisioned, and Terraform cannot create one: on an account without it, every plan of this layer fails on the organisation lookup. Choose the team name once, outside Terraform - in the Zero Trust dashboard, or with `POST /accounts/<account_id>/access/organizations`.

From then on the layer always adopts the existing organisation (read in `organization_lookup.tf`) and owns its settings. The first apply overwrites the dashboard's session, seat and login values with this layer's, and sets the display name to `zero_trust_organization_name` - the team name when that is unset. Leave `zero_trust_team_name` unset to keep the current team name, or set it to assert it. Renaming an existing team domain breaks active Access URLs and WARP registrations, so a value that differs from the current name fails the plan unless `allow_team_name_change = true`. Set that for the renaming run only, then set it back.

### Secrets Injection
Identity provider client secrets (such as Microsoft Entra ID application registration secrets) must never be committed to `.tfvars` files. They are supplied at plan time, keyed by the `identity_providers` key, from the `<account>-plan` environment's `TF_VAR_IDENTITY_PROVIDER_SECRETS`:

```bash
export TF_VAR_identity_provider_secrets='{"entra_id":"<the_secret>"}'
```

The pipeline exports it on every plan, so it must be set whenever this layer is planned. The plan fails for an OAuth-type provider (`azureAD`, `oidc`, `okta`, `google` and the like) with no secret, and for a secret whose key matches no provider. `{}` is therefore valid only on an account that declares no OAuth-type provider; SAML and the one-time PIN need none.

Service token client secrets are generated by Cloudflare and held in plain text in this layer's state, and so in its saved plan artifact. No output exposes them - only `service_token_client_ids` and `service_token_expires_at` - and the plan summary carries resource addresses and actions only.

Access applications carry [resource tags](../.github/workflows/README.md#resource-tags) from the `access_applications` section of `tags.tfvars`, separate from the Access tags in `access_applications[*].tags`.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `restricted_policy_decisions` | `["bypass"]` | Fails the plan if an Access policy uses `bypass`, which removes authentication entirely. `bypass` combined with `include.everyone` is refused whatever this says. |
| `allowed_email_domains` | `[]` (any) | When set, fails the plan if an `include` rule in an access group or policy admits an `emails` address or `email_domains` entry outside the list. `exclude` and `require` are not checked. |
| `lock_dashboard_to_read_only` | `false` | When enabled, locks the Zero Trust dashboard to read-only, establishing GitOps as the sole modification route. `ui_read_only_toggle_reason` records why it was lifted. |
| `default_session_duration` | `"24h"` | Default session lifespan before re-authentication is required. |
| `default_warp_auth_session_duration` | `"24h"` | The same, for sessions authenticated through the WARP client. |
| `user_seat_expiration_inactive_time` | `"730h"` | How long an inactive user keeps a seat. Cloudflare's minimum. |
| `auto_redirect_to_identity` | `false` | Whether the login page skips straight to the only identity provider. |
| `allow_authenticate_via_warp` | `false` | Whether a WARP session satisfies Access without a separate login. |
| `allow_team_name_change` | `false` | Fails the plan if `zero_trust_team_name` differs from the current team name. |
| `default_service_token_duration` | `"8760h"` | Validity for a service token that sets no `duration`: one year. A token may still set its own, including `"forever"`, and nothing refuses it. |

---

## Device Posture

The `device_posture` layer manages the checks a device must pass before an Access or Gateway policy lets it through - Cloudflare One Client checks run on the device (client running, OS version, disk encryption, firewall, a signed EDR binary, a corporate serial number) - and the service provider integrations that read a verdict from an MDM or EDR: Intune, CrowdStrike, SentinelOne, Kolide, Tanium, Workspace ONE, Uptycs or a custom API.

It is deliberately separate from `zerotrust`. Two layers consume a posture rule - Access policies in `zerotrust` and Gateway policies in `gateway`. Tier 2 puts it ahead of `zerotrust` (Tier 3). `gateway` is Tier 2 as well and applies alongside it, which is harmless when adding a rule: a policy can only name a rule by an ID read after this layer has applied. It also keeps the MDM and EDR credentials out of `zerotrust` state, which already holds identity provider secrets and service tokens.

Uptycs can be connected as an integration, but no posture rule type reads it yet.

```hcl
# accounts/<account>/device_posture.tfvars - the integration needs TF_VAR_DEVICE_POSTURE_INTEGRATION_SECRETS
device_posture_rules = {
  require_client = { name = "Cloudflare One Client Running", type = "warp" }

  windows_supported_build = {
    name      = "Windows 11 23H2 or Later"
    type      = "os_version"
    platforms = ["windows"]
    input     = { operating_system = "windows", operator = ">=", version = "10.0.22631" }
  }

  intune_compliant = {
    name            = "Intune Compliant"
    type            = "intune"
    integration_key = "intune"
    input           = { compliance_status = "compliant" }
  }
}

device_posture_integrations = {
  intune = {
    name   = "Microsoft Intune"
    type   = "intune"
    config = { client_id = "<application id>", customer_id = "<tenant id>" }
  }
}
```

### Referencing a Rule
Neither consuming layer can read this layer's state, so a rule is referenced by ID: apply it, read `device_posture_rule_ids` from this layer's outputs (see [Reading a layer's outputs](#reading-a-layers-outputs)), and put the ID in a rule set's `device_posture_ids` in `zerotrust.tfvars` - `access_policies.<key>.require.device_posture_ids`, for instance - or in `gateway_policies.<key>.device_posture_check_ids` in `gateway.tfvars`.

Renaming a rule replaces it and changes its ID. Removing one that a policy still names leaves the policy requiring a check nothing can pass - and because this layer applies before `zerotrust`, and alongside `gateway`, removing both in one run can delete the rule before the policy stops naming it. Remove the reference, apply, then remove the rule.

### Secrets Injection
An integration's credential never goes in `.tfvars`. It is supplied at plan time, keyed by integration, from the `<account>-plan` environment's `TF_VAR_DEVICE_POSTURE_INTEGRATION_SECRETS`:

```bash
export TF_VAR_device_posture_integration_secrets='{"intune":{"client_secret":"<entra_app_client_secret>"}}'
```

The plan fails for an integration missing a setting or credential its type needs, and for a credential no integration reads. Cloudflare tests the connection on create, so a wrong credential still fails at apply. The example account trees keep their integrations commented out, because CI plans this layer offline with no secrets.

| Integration type | `config` it needs | Secret keys |
|---|---|---|
| `intune` | `client_id`, `customer_id` | `client_secret` |
| `crowdstrike_s2s` | `client_id`, `customer_id`, `api_url` | `client_secret` |
| `kolide` | nothing | `client_secret` |
| `sentinelone_s2s`, `tanium_s2s` | `api_url` | `client_secret` |
| `workspace_one` | `client_id`, `api_url`, `auth_url` | `client_secret` |
| `uptycs` | `customer_id` | `client_key`, `client_secret` |
| `custom_s2s` | `api_url`, `access_client_id` | `access_client_secret` |

### Governing defaults

| Setting                         | Default      | Effect |
| ---------------------------------| --------------| --------|
| `default_posture_schedule`      | `"5m"`       | Client re-check interval, stated explicitly as Cloudflare's own default. Applied to device checks other than `warp`, `gateway` and `tanium`. |
| `default_integration_interval`  | `"10m"`      | How often Cloudflare polls a service provider. |
| `derive_posture_expiration`     | `true`       | A rule with no expiration gets twice its polling period: its schedule for a device check, or its integration's interval for a service provider check. Without one, a device that stops reporting keeps its last pass indefinitely. `warp` and `gateway` checks, and rules that read through an `integration_id`, get none. |
| `require_signed_binary_checks`  | `true`       | Fails the plan for a `file`, `application`, `sentinelone` or `carbonblack` check with no `input.thumbprint`, which any file at that path would pass. A `file` check with `exists = false` is exempt. |
| `restricted_posture_rule_types` | `["tanium"]` | Refuses the legacy Access-only Tanium check, which Gateway cannot evaluate. |

Whatever `derive_posture_expiration` says, an explicit expiration shorter than twice the polling period fails the plan.

A firewall check with `enabled = false` always fails the plan: it passes only devices whose firewall is off.

### Out of Scope
- **Zero Trust lists:** the serial number or device ID list a `serial_number` or `unique_client_id` check reads is not managed by this layer, and is referenced by `list_id`. It can be created as a `SERIAL` or `DEVICE` entry in the `gateway` layer's `gateway_lists`; this layer cannot read that state, so copy the ID from the `gateway` layer's `lists` output after it applies.
- **Client certificates:** the signing certificate a `client_certificate_v2` check validates against is uploaded separately, and referenced by `certificate_id`.
- **WARP client deployment.** Device profiles, split tunnels and client settings are the [`devices`](#devices-cloudflare-one-client) layer's.

---

## Devices (Cloudflare One Client)

The `devices` layer manages what the Cloudflare One Client (WARP) does on each device, through the [`device_profiles`](https://github.com/CloudflareLandingZone/terraform-cloudflare-lz-device-profiles) module: the account-wide device settings, the default device profile, custom profiles that override it for a matched set of devices, their split tunnels, and their Local Domain Fallback lists. It is account-scoped and reads no zone.

It is its own layer because a device profile decides what reaches Gateway at all. Traffic a split tunnel excludes is never evaluated by any DNS, network or HTTP policy and never logged, and with the Gateway proxy off in device settings, no network or HTTP policy sees device traffic - while the `gateway` layer's plan, and the dashboard, still show every policy as enforced. Its token holds the same `Zero Trust:Edit` as `gateway` and `device_posture`; the separation is of state and of review.

```hcl
# accounts/account_a/devices.tfvars
device_settings = {
  gateway_proxy_enabled                 = true
  gateway_udp_proxy_enabled             = true
  root_certificate_installation_enabled = false
  use_zt_virtual_ip                     = false
  disable_for_time                      = 3600
}

device_default_profile = {
  service_mode = { mode = "warp" }
  split_tunnel = {
    mode    = "exclude"
    entries = [{ host = "videoconf.example.com", description = "Inspected at the vendor" }]
  }
  fallback_domains = {
    domains = [{ suffix = "corp.example.com", dns_servers = ["192.0.2.53"] }]
  }
}

device_custom_profiles = {
  contractors = {
    name       = "Contractors"
    precedence = 20
    match      = { user_group_names = ["Contractors"] }
    split_tunnel = {
      mode    = "include"
      entries = [{ address = "198.51.100.0/24" }]
    }
  }
}
```

### Profiles and matching

A device gets the first enabled custom profile it matches, in ascending `precedence`, and the default profile if it matches none. `precedence` is required and unique. `match` takes `user_emails`, `user_group_names`, `user_group_ids`, `user_group_emails` and `os_names`, compiled to `( identity terms OR'd ) and ( os_names )`; `match_expression` replaces it with raw wirefilter for anything else (`os.version`, `network`, a SAML attribute). A custom profile that matches every device is refused: that is the default profile's job, and a catch-all custom profile makes the default unreachable. Read `match` in the `device_custom_profiles` output after the first apply to confirm what a compiled profile selects.

`service_mode.mode` is `warp` (Traffic and DNS), `1dot1` (DNS only), `warp_tunnel_only` (Traffic only), `proxy` (local proxy, needs `port`) or `posture_only`. Only `warp` puts every Gateway policy type in play, and the platform allows only `warp` until `allowed_device_service_modes` is widened.

An attribute a profile leaves unset does not keep what the dashboard holds. Provider 5.23 fills most with its own default - `allowed_to_leave = true`, `switch_locked = false`, `captive_portal = 180` - which is why the layer applies `default_device_*` for the three lock-down switches, and why the first plan after adopting the default profile has to be read line by line.

### Split tunnels

Each profile has one `split_tunnel = { mode, entries }`. In `exclude` mode everything goes through Cloudflare except the entries; in `include` mode only the entries do. Cloudflare keeps one mode per profile, so the layer sends only that mode's list. Each entry is exactly one of `address` (a CIDR written as its network address, `/32` for one host) or `host` (a domain, optionally `*.`).

A managed list replaces Cloudflare's own. In exclude mode, Cloudflare's default exclusions - RFC 1918, CGNAT, link-local, multicast - would vanish the moment a profile adds one entry, and printers, NAS boxes and captive portals would start going through Cloudflare. So `baseline_split_tunnel_excludes` is prepended to every exclude list unless the profile sets `include_baseline = false`, which is how a profile sends a private range such as `10.0.0.0/8` through the client to a tunnel.

The plan fails for an exclusion broader than a /8 of routable space (`0.0.0.0/0`, `64.0.0.0/2`, `2000::/3`) or a wildcard over a whole top-level domain (`*.com`), unless `allow_broad_split_tunnel_excludes` is set; for an include list with nothing in it, which would send no traffic to Gateway at all; and for duplicate or malformed entries.

### Local Domain Fallback

`fallback_domains = { domains, include_baseline }` lists suffixes the client resolves with the device's own resolver, or the given `dns_servers`, rather than Gateway. Like the split tunnel, a managed list replaces Cloudflare's defaults, so `baseline_fallback_domains` (`local`, `home.arpa`, `corp` and the rest) is prepended unless `include_baseline = false`. Unset leaves the list unmanaged. Provider 5.23 cannot delete a fallback list: removing one from a profile drops it from state and leaves the last list at Cloudflare.

### Device settings

`device_settings` holds the account-wide switches: the Gateway TCP and UDP proxy, Cloudflare root CA installation (which TLS decryption in `gateway` depends on), CGNAT virtual IPs, admin override codes (`disable_for_time`) and the external emergency disconnect signal. Provider 5.23 cannot import this object, so the first apply writes it from `devices.tfvars` alone. The four switches are therefore required: copy each from the dashboard before setting `device_settings`, or the first apply could switch the proxy off across the fleet by omission. Setting it back to `null` deletes it at Cloudflare, with a reset nobody documents; use a `removed` block with `destroy = false` to stop managing it.

### Adopting what already exists

The default profile exists on every account. `layers/devices/imports.tf` adopts it whenever `device_default_profile` is set (import id: the account ID), and because that import reads the profile during the plan, `devices` is not in CI's offline plan. Custom profiles made in the dashboard are not matched by name: applied alongside one, the layer creates a second profile. To adopt one, map its `device_custom_profiles` key to the existing policy ID in `device_custom_profile_import_ids`, in that account's `devices.tfvars` (import id: `<account_id>/<policy_id>`). `imports.tf` carries the API query that lists the IDs.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `default_device_switch_locked` | `true` | Users cannot switch the client off. An admin override code is the sanctioned way out. |
| `default_device_allowed_to_leave` | `false` | Users cannot log the device out of the organisation. |
| `default_device_allow_mode_switch` | `false` | Users cannot move the client to a mode Gateway sees less of. |
| `allowed_device_service_modes` | `["warp"]` | Fails the plan for any other client mode. |
| `allow_broad_split_tunnel_excludes` | `false` | Fails the plan for an exclusion broader than a /8 of routable space, or `*.<tld>`. |
| `baseline_split_tunnel_excludes` | Cloudflare's default exclusions | Prepended to every exclude-mode list. |
| `baseline_fallback_domains` | Cloudflare's default suffixes | Prepended to every managed fallback list. |

### Out of Scope

- **Client deployment.** Packaging the client and its MDM enrolment parameters is the MDM's job.
- **Global acceleration, managed networks, device IP profiles, DEX tests and certificates on the default profile.** Not modelled; set in the dashboard.
- **What a split tunnel host matches.** Whether `example.com` also covers its subdomains is Cloudflare's behaviour, not checked here; use `*.example.com` where subdomains are meant.

### Not yet verified against a live account

- Nothing here has been applied. Every guardrail has been fired and every resource planned offline against provider 5.23.0.
- The client mode names (`warp`, `1dot1`, `warp_tunnel_only`, `proxy`, `posture_only`), the `os.name` values and the two baseline lists follow Cloudflare's documentation; the provider does not enumerate any of them.
- Whether Cloudflare returns split tunnel and fallback entries in the order sent is not known. If it reorders them, the plan after the first apply shows a diff on every run; order the entries in `devices.tfvars` to match what the API returns.
- Moving an existing profile from one split tunnel mode to the other sends the new list and leaves the other unset. How the API treats the old list on that change has not been seen.

---

## Cloudflare Tunnel

The `tunnels` layer manages Cloudflare Tunnels: outbound-only `cloudflared` connectors that publish origins on a private network without opening an inbound port, the proxied DNS record behind each published hostname, Cloudflare Mesh nodes, and the private network routes and virtual networks WARP clients reach through a tunnel or node.

It is deliberately separate from `zerotrust`. Access decides *who* may reach an application; a tunnel decides *what* is reachable at all. Separate state and separate tokens mean an Access policy change cannot delete a tunnel, and a tunnel change cannot loosen a policy.

```hcl
# accounts/account_a/prod/tunnels.tfvars
cloudflare_tunnels = {
  london_dc = {
    name = "lon-dc-01"
    ingress = [
      { hostname = "grafana.example.com", zone_key = "primary", path = "^/api/", service = "http://grafana-api.internal:3000" },
      { hostname = "grafana.example.com", zone_key = "primary", service = "http://grafana.internal:3000" },
    ]
  }
  manchester_dc = { name = "man-dc-01" }
}

mesh_nodes = {
  leeds_branch = { name = "leeds-branch-01" }
}

tunnel_virtual_networks = {
  manchester = { name = "man-dc" }
}

tunnel_routes = {
  london_servers     = { network = "172.16.10.0/24", tunnel_key = "london_dc" }
  manchester_servers = { network = "172.16.10.0/24", tunnel_key = "manchester_dc", virtual_network_key = "manchester" }
  leeds_lan          = { network = "10.70.0.0/16", mesh_node_key = "leeds_branch" }
}
```

### Public Hostnames
Ingress rules are evaluated in order and the first match wins, so a path-specific rule goes above the bare hostname it narrows. A catch-all rule (`default_catch_all_service`, a 404 by default, or the tunnel's own `catch_all_service`) is appended automatically, because `cloudflared` requires the last rule to match everything. A hostname may appear in one tunnel only.

A tunnel can also set its own `config_src`. One set to `"local"` takes its rules from the connector's own config file, so it must declare no `ingress` - the plan fails if it does - and it gets no remote configuration, no catch-all and no CNAMEs from this layer.

Every rule with a `zone_key` gets its proxied CNAME (`<tunnel-id>.cfargotunnel.com`) created in that zone by this layer, in the same apply as the tunnel, so a hostname cannot exist without the record that routes to it. Do not also declare that record in `dns.tfvars`: Cloudflare refuses a second record of the same name.

A published hostname is reachable by anybody on the internet unless an Access application in `zerotrust` covers it. This layer cannot see that layer's state, so it cannot check. Pair every hostname with an application there, and set `origin_request.access` so `cloudflared` also validates the Access token at the origin.

### Connector Tokens
No tunnel secret is sent, so Cloudflare generates one it never returns, and the layer never reads the connector token. State and outputs hold nothing that can run a connector, and the `tunnels` environment carries no `TF_VAR_` secret. Fetch a token when installing a connector - from the dashboard, `cloudflared tunnel token <tunnel-id>`, or `GET /accounts/<account_id>/cfd_tunnel/<tunnel_id>/token` - and deliver it to the host through a secret store. A tunnel shows `inactive` until a connector runs.

Redundancy is more connectors on one tunnel, not more tunnels: run `cloudflared` with the same token on a second host.

### Cloudflare Mesh Nodes
A Mesh node is a host running the Cloudflare One Client headless, or the `cloudflare/mesh` container. Where a `cloudflared` tunnel only lets WARP devices reach in, a Mesh node carries traffic both ways, so hosts behind it can also reach WARP devices and other sites. It publishes no public hostnames. The API, provider and some dashboard URLs still call it a WARP Connector (`warp_connector`).

Declare nodes in `mesh_nodes` and route to one with `mesh_node_key` in place of `tunnel_key`. Every route sets exactly one of the two. Mesh routes share the account's routing table with tunnel routes, so the same virtual network rules and route guardrails apply. `ha` defaults to `false`. `ha = true` creates a node for high-availability replicas. Cloudflare fixes it at creation, so changing it replaces the node. The `tunnel` module and this layer require provider 5.27 or later, the first release that reads `ha` back correctly; on older releases an HA node would be replaced on every apply. The failover method (local VIPs or an AWS ENI) is set on the hosts or in the dashboard, not in this layer.

As with tunnels, no secret is sent and the token is never read. Fetch it when installing a node, from the dashboard or `GET /accounts/<account_id>/warp_connector/<tunnel_id>/token`. The `tunnels` token needs `Cloudflare One Connector: WARP Write` for Mesh nodes. `bootstrap-account-tokens.sh` grants it, but a token made before Mesh support was added must be re-created or given that permission before the first node is declared.

### Adopting existing Mesh nodes
A node made in the dashboard, often so its host could be installed before the pipeline ran, is not matched by name: applied alongside it, the layer creates a second node of the same name, with a new ID and a token no host is running. Declare the node in `mesh_nodes` as usual, then map its key to the node's existing ID in `mesh_node_import_ids`, and `layers/tunnels/imports.tf` imports it (import id: `<account_id>/<node_id>`). `imports.tf` carries the API query that lists the IDs.

```hcl
# accounts/account_a/prod/tunnels.tfvars
mesh_node_import_ids = {
  leeds_branch = "00000000-0000-0000-0000-000000000000"
}
```

Read the first plan before approving it. It must show the import and no replacement: `ha` forces replacement, which issues a new ID and token, so set it to what the node already has. A dashboard-made node may have HA on. A different `name` is only a rename in place. Once the apply has adopted the node, the entry is a no-op and can be removed.

### Out of Scope
- **Running `cloudflared` or a Mesh node:** connectors and nodes are deployed on the origin network by whatever manages those hosts.
- **Who may use a route:** a private network route makes a range reachable by an enrolled device. Restricting it to people is a Gateway network policy or an Access application with a private destination.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `default_tunnel_config_src` | `"cloudflare"` | Remotely managed: the ingress rules here are what every connector runs, and a dashboard edit shows up as drift. |
| `default_catch_all_service` | `"http_status:404"` | Unmatched requests get a 404 rather than falling through to a real service. |
| `allow_no_tls_verify` | `false` | Fails the plan if an origin setting disables certificate verification. Use `ca_pool` or `origin_server_name` instead. |
| `allow_unmanaged_tunnel_hostnames` | `false` | Fails the plan if an ingress rule has no `zone_key`, since nothing would route the hostname to the tunnel. |
| `allow_default_tunnel_route` | `false` | Prohibits `0.0.0.0/0` or `::/0` tunnel routes, which would make one connector the internet egress for every WARP device. |
| `allow_public_tunnel_route_prefixes` | `false` | Restricts tunnel routes to RFC 1918, RFC 6598 or IPv6 ULA ranges. |

---

## Logpush

The `logpush` layer manages Logpush jobs: one dataset, pushed from an account or a zone, to one destination - a SIEM, an HTTP endpoint or an object store. It is how Cloudflare's logs leave Cloudflare: the account audit trail, Gateway and Access activity, and every HTTP request and firewall event on a zone.

> **Enterprise only.** Cloudflare refuses a Logpush job on any other plan. On an account without it, leave `logpush_jobs = {}`.

```hcl
# accounts/account_a/logpush.tfvars - an account dataset, in the account folder
logpush_jobs = {
  audit_archive = {
    dataset = "audit_logs"
    # No destination_conf: an R2 URI carries its access key, so it arrives in TF_VAR_logpush_destination_secrets
    output_options = {
      field_names = ["When", "ActionType", "ActorEmail", "ActorIP", "ResourceType", "ResourceID"]
    }
  }
}
```

```hcl
# accounts/account_a/prod/logpush.tfvars - a zone dataset, in the environment that owns the zone
logpush_jobs = {
  primary_http_requests = {
    dataset          = "http_requests"
    zone_key         = "primary" # zones.tfvars must give this zone zone_tier = "enterprise"
    destination_conf = "s3://example-com-logs/http_requests/{DATE}?region=eu-west-2&sse=AES256"
    filter = <<-JSON
      {"where":{"and":[{"key":"ClientRequestPath","operator":"!eq","value":"/healthz"}]}}
    JSON
    output_options = {
      field_names = ["EdgeStartTimestamp", "RayID", "ClientIP", "ClientRequestHost", "ClientRequestURI", "EdgeResponseStatus"]
    }
  }
}
```

### Scope
Each dataset is produced per zone (`http_requests`, `dns_logs`, ...) or per account (`audit_logs`, `gateway_dns`, `access_requests`, ...), and a few, such as `firewall_events`, at both. A job for a zone dataset names a `zone_key`; a job for an account dataset does not. An account dataset job normally goes in the account folder's `logpush.tfvars`, and a zone job in the `logpush.tfvars` of the environment that owns the zone, next to its `zones.tfvars`. The catalogue that decides which is `logpush_zone_datasets` and `logpush_account_datasets` in `layers/logpush/variables.tf`, and a job in the wrong scope, or on a dataset in neither list, fails the plan rather than the apply.

A zone-scoped job also needs its zone on Enterprise. The layer reads `zone_tier` from `zones.tfvars` and fails the plan below `logpush_min_zone_tier`, so declare the zone's real plan there. A zone with no `zone_tier` counts as `default_zone_tier`, which is `free`, and fails.

`output_options.field_names` is required on every job. Cloudflare has no "all fields" option, and each dataset's page in the Logpush documentation lists its fields.

### Destinations and Secrets
A destination with no credential in its URI - S3, Google Cloud Storage - is committed as `destination_conf`. One that carries a credential - R2 access keys, a Splunk HEC token, a Datadog API key, an Azure SAS, an HTTP auth header - is not: the job leaves `destination_conf` out, and the whole URI is supplied at plan time, keyed by job:

```bash
export TF_VAR_logpush_destination_secrets='{"audit_archive":"r2://<bucket>/audit/{DATE}?account-id=<id>&access-key-id=<key_id>&secret-access-key=<secret>"}'
```

The plan fails on a credential-shaped `destination_conf` in a `.tfvars`, on a job with neither or both, and on a secret keyed to no job.

Where Cloudflare asks for proof of control before it will push - object stores such as S3 and Google Cloud Storage - it writes a challenge file into the destination, and the file's contents go in `TF_VAR_logpush_ownership_challenges` under the job's key. A challenge keyed to no job fails the plan.

Both are read by the plan, so the pipeline takes them from the `<account>-plan` environment (`TF_VAR_LOGPUSH_DESTINATION_SECRETS`, `TF_VAR_LOGPUSH_OWNERSHIP_CHALLENGES`), not the apply one. Both reach state and the saved plan in plain text.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `default_logpush_job_enabled` | `true` | A declared job pushes. The provider's own default is disabled, which looks configured and ships nothing. |
| `default_logpush_timestamp_format` | `"rfc3339"` | Parsed by every SIEM without a custom rule, and what a dashboard-built job uses. The API's own default is `unixnano`. |
| `default_logpush_output_type` | `"ndjson"` | One record format across every job. |
| `default_cve_2021_44228_redaction` | `true` | Rewrites `${` to `x{` in the output, so a Log4Shell lookup string a client sent never reaches a downstream log processor intact. |
| `logpush_min_zone_tier` | `"enterprise"` | Fails the plan for a zone-scoped job on a lower plan, which Cloudflare would refuse at apply. |
| `required_logpush_account_datasets` | `[]` | Account datasets the account folder must push, e.g. `["audit_logs"]`. Empty by default because Logpush is Enterprise-only. Checked only in the account folder, and only when it has a `logpush.tfvars`: environment folders and accounts without Logpush are never checked. Set it per customer in the account folder's `logpush.tfvars`, or fleet-wide here. |
| `allow_logpush_sampling` | `false` | Fails the plan if a job samples its output. A sampled log drops the event that matters as readily as any other. |
| `allow_insecure_logpush_destinations` | `false` | Fails the plan for a plain `http://` destination or `insecure-skip-verify=true`, checked against secret destinations too. |

### Out of Scope
- **The destination itself:** buckets, bucket policies, SIEM indexes and HEC tokens are created where they live. An R2 log bucket can come from the `r2` layer; its access key cannot, by design.
- **Ownership challenge automation:** the token is read out of the destination, which this layer holds no credential for.

---

## Gateway (Secure Web Gateway)

The `gateway` layer manages outbound corporate egress filtering: DNS policies, network L4 policies, HTTP L7 inspection rules, resolver policies, egress policies, account-level Gateway settings, automated root CA certificate lifecycle, and the Zero Trust lists, custom DLP profiles and DNS locations those policies read.

### Enforcement Pipelines

| Pipeline | Inspection Point | Visibility Scope | Typical Actions |
|---|---|---|---|
| `dns` | Resolves query prior to connection | Hostname only. Blind to payload or path | `allow`, `block`, `override`, `safesearch`, `ytrestricted` |
| `network` | L4 connection (TCP/UDP/ICMP) | Ports, IP addresses, TLS SNI | `allow`, `block`, `l4_override` |
| `http` | Decrypted L7 HTTP/HTTPS traffic | Full URL path, query strings, headers, body | `allow`, `block`, `on`, `off`, `scan`, `noscan`, `isolate`, `noisolate`, `quarantine`, `redirect` |
| `resolver` | DNS query, before it is answered | Hostname, categories, source, DNS location, identity | `resolve` |
| `egress` | Proxied L4 traffic, before the connection is made | Destination and source IPs, ports, protocols, identity, posture. Hostnames only with host selectors on | `egress` |

An action from another pipeline fails the plan. `override`, `l4_override`, `quarantine` and `redirect` each need their matching `settings` block. Selectors are per pipeline too: `domains` and `hosts` (and their list forms) on `dns` and `http`; `sni_domains`, `sni_hosts`, their list forms, `destination_ports` and `protocols` on `network` only; methods, file types, DLP profiles and URL lists on `http` only; DNS locations on `dns` and `resolver` only. A `resolver` policy takes no applications, lists, resolved addresses or posture checks. An `egress` policy takes `destination_ip_cidrs`, `source_ip_cidrs`, `destination_ports`, `protocols` and IP lists, plus `domains`, `hosts`, `applications`, `content_categories` and domain or host lists when host selectors are on; it takes no schedule, expiration, block text or notification. A policy with no selector fails unless it sets `match_all_traffic = true`, which `allow`, `off`, `noscan`, `noisolate` and `resolve` may not. `device_posture_check_ids` sits on the policy itself, not under `match`.

### Precedence Architecture
Gateway evaluates policies in ascending precedence order within each pipeline. Lower precedence numbers execute first.

Precedence is allocated across the whole account, though, not per pipeline: no two Gateway policies of any type may share a number, and a duplicate fails the plan. Numbers below `reserved_precedence_ceiling` (default `100`) are strictly reserved for platform baseline policies, which use 10 to 60. Custom rules in account configuration must specify precedence values of 100 or higher, with recommended intervals of 100 to permit future rule insertion.

```hcl
gateway_policies = {
  allow_sanctioned_smtp = {
    name       = "Allow Sanctioned SMTP Relay"
    type       = "network"
    action     = "allow"
    precedence = 100
    match = {
      destination_ip_cidrs = ["203.0.113.25/32"]
      destination_ports    = [587]
      protocols            = ["tcp"]
    }
  }

  block_direct_smtp = {
    name       = "Block Direct Outbound SMTP"
    type       = "network"
    action     = "block"
    precedence = 200
    match      = { destination_ports = [25, 465, 587], protocols = ["tcp"] }
  }
}
```

### Resolver Policies
A `resolver` policy chooses which upstream answers a DNS query. It filters nothing: the `dns` policies still run before and after it. Use it for names only private DNS servers can answer, such as an Active Directory domain, when those servers are reachable from Cloudflare's network through a tunnel, mesh or WAN on-ramp. Use Local Domain Fallback in the `devices` layer only when the server is reachable from the device alone.

A `resolve` policy names exactly one target: `dns_resolvers` (up to 10 IPv4 and 10 IPv6 upstreams), `resolve_dns_through_cloudflare`, or `resolve_dns_internally`. A private upstream needs `route_through_private_network = true`; `vnet_id` defaults to the account's default virtual network.

```hcl
gateway_policies = {
  resolve_internal_ad = {
    name       = "Resolve Internal AD DNS"
    type       = "resolver"
    action     = "resolve"
    precedence = 900
    match      = { domains = ["corp.example"] }
    settings = {
      dns_resolvers = {
        ipv4 = [
          { ip = "10.0.0.53", route_through_private_network = true },
          { ip = "10.0.1.53", route_through_private_network = true },
        ]
      }
    }
  }
}
```

The device applies Local Domain Fallback before Gateway sees the query. A domain covered by a fallback entry in the `devices` layer, including the baseline `local` suffix for a `.local` domain, never reaches the resolver policy. Remove it from the device profile's fallback list in the same change.

Cloudflare does not update a resolver policy when the virtual network behind a route changes. Recreate the policy after moving the route.

### Egress Policies
An `egress` policy chooses the public IP that proxied traffic leaves Cloudflare from. It filters nothing. Use it with dedicated egress IPs (an Enterprise add-on), so a SaaS provider or partner can allow-list a known source address. Dedicated IPs apply only to traffic Gateway proxies, so `gateway_proxy_enabled` (and `gateway_udp_proxy_enabled` for HTTP/3) must be on in the `devices` layer. They do not apply to private network traffic over Tunnel or WAN, or to ICMP.

Without `settings.egress`, the policy uses Cloudflare's default shared egress addresses. With it, the policy uses the dedicated IPv4 address and IPv6 range named, and `ipv4_fallback` is required: each dedicated IP sits in one data centre, so the fallback is a dedicated IPv4 in another one, or `"0.0.0.0"` for default egress from the nearest location. Allow-list every primary and fallback address at the provider, or a failover breaks access.

Once dedicated IPs are assigned, traffic that matches no egress policy leaves from the nearest dedicated IP. Cloudflare advises a default-egress catch-all at the bottom **before** the IPs are assigned, because IP geolocation databases take weeks to learn new addresses. Move traffic onto the dedicated IPs with narrower policies above it.

```hcl
gateway_policies = {
  egress_allowlisted_saas = {
    name       = "Egress via Dedicated IPs to Allow-listed SaaS"
    type       = "egress"
    action     = "egress"
    precedence = 1000
    match      = { destination_ip_list_keys = ["allowlisted_saas_ranges"] }
    settings = {
      egress = {
        ipv4          = "203.0.113.10"
        ipv6          = "2001:db8:1:2::/64"
        ipv4_fallback = "203.0.113.20"
      }
    }
  }

  egress_default_catch_all = {
    name       = "Default Egress for All Other Traffic"
    type       = "egress"
    action     = "egress"
    precedence = 1900
    match      = { protocols = ["tcp", "udp", "icmp"] }
  }
}
```

Matching on `domains`, `hosts`, `applications` or `content_categories` needs `gateway_settings.host_selector.enabled = true`. Devices must also be in Traffic and DNS mode, and any DNS location on the account turns host selectors off. The plan fails if a policy uses one while this layer manages the setting as off. Where a DNS location exists, match on destination IPs instead.

### Lists, DLP profiles and DNS locations

Three kinds of Zero Trust object that policies point at live in this layer too, each through its own module, so a policy and the object it reads change in one plan under one approval. A policy names them by key, and the layer resolves each key to the object's UUID.

| Variable | Module | Read by |
|---|---|---|
| `gateway_lists` | [`zerotrust_list`](https://github.com/CloudflareLandingZone/terraform-cloudflare-lz-zerotrust-list) | `domain_list_keys`, `host_list_keys`, `sni_domain_list_keys`, `sni_host_list_keys`, `url_list_keys`, `destination_ip_list_keys`, `source_ip_list_keys` under `match`, and `identity.user_email_list_keys` |
| `gateway_dlp_profiles` | [`dlp_profile`](https://github.com/CloudflareLandingZone/terraform-cloudflare-lz-dlp-profile) | `match.dlp_profile_keys`, and `gateway_dlp_profile_keys` for the baseline DLP rule |
| `gateway_dns_locations` | [`dns_location`](https://github.com/CloudflareLandingZone/terraform-cloudflare-lz-dns-location) | `match.dns_location_keys`, on `dns` policies only |

```hcl
gateway_lists = {
  threat_feed_domains = {
    name  = "Threat feed domains"
    type  = "DOMAIN"
    items = [{ value = "example.net", description = "Placeholder" }]
  }
}

gateway_policies = {
  block_threat_feed_domains = {
    name       = "Block threat feed domains"
    type       = "dns"
    action     = "block"
    precedence = 170
    match      = { domain_list_keys = ["threat_feed_domains"] }
  }
}
```

A list selector compiles to Cloudflare's `in $<uuid>` form, one term per list, OR'd with the other destination terms. `source_ip_list_keys` is OR'd with `source_ip_cidrs`. The list's type has to suit the selector - DOMAIN for the domain, host and SNI selectors, IP for the IP selectors, URL for `url_list_keys`, EMAIL for `user_email_list_keys` - and a mismatch fails the plan, because Cloudflare accepts it and the rule never matches. Terraform owns every entry: one added in the dashboard is removed by the next apply. Changing a list's entries changes what every policy reading it matches, and none of those policies shows in the plan.

`gateway_dlp_profiles` creates custom profiles, each with its entries as separate `cloudflare_zero_trust_dlp_custom_entry` resources. A pattern that does not compile under RE2, or that matches the empty string - and so every request body - fails the plan. Cloudflare's predefined profiles already exist on every account and are not created here; name one by UUID in `gateway_dlp_profile_ids` or a policy's `match.dlp_profile_ids`, since no data source resolves a profile by name.

`gateway_dns_locations` creates sites whose DNS is filtered without the Cloudflare One client. Every endpoint is off unless enabled. The IPv4 endpoint needs the site's public egress range in `networks` (or a dedicated address pair), because on the shared resolver addresses that is the only thing tying a query to the site. An IPv6, DoH or DoT endpoint with no source restriction - and, for DoH, no `require_token` - answers anybody who learns its address and lets them resolve through the account's policies, so it fails the plan unless the location sets `allow_unrestricted_endpoints = true`. At most one location may set `client_default`. The addresses to configure on the site are in the `dns_locations` output after apply.

### Account Settings & TLS Decryption
`gateway_settings = null`, the platform default, leaves the account's Gateway settings unmanaged, and the dashboard stays authoritative. The settings object already exists on every Zero Trust account, so whenever `gateway_settings` is set, `layers/gateway/imports.tf` adopts it at `module.gateway.cloudflare_zero_trust_gateway_settings.this["<account_id>"]` (import id: the account ID) rather than letting the first apply write it from this configuration alone. The import is a no-op once the object is in state. Read the first plan after it for fields it would clear. Setting `gateway_settings` back to `null` drops the object from state and leaves its last configuration at Cloudflare.

With `gateway_settings` unmanaged or `tls_decrypt.enabled` false, any HTTP policy other than Do Not Inspect fails the plan, selected baseline HTTP policies included, unless `allow_uninspected_http_policies = true`. Gateway applies HTTP policies only to HTTPS it has decrypted, so without inspection such a rule sees plaintext HTTP alone while the dashboard shows it as active.

Policies made in the dashboard are not matched by name: a policy with the same name here becomes a second copy, and a shared precedence fails the create with 409. To adopt one, map its `name` to its existing rule ID in `gateway_policy_import_ids` (import id `<account_id>/<rule_id>`). The query that lists them is in `imports.tf`. The inspection certificate, lists, DLP profiles and DNS locations are not imported. An account whose CA is already active names it with `gateway_settings.certificate.id`.

The `gateway_settings` object configures account-wide Gateway posture:
- `tls_decrypt.enabled`: Controls whether Gateway intercepts and decrypts outbound HTTPS connections.
- `protocol_detection.enabled`: Identifies protocols from packet contents rather than relying solely on destination ports.
- `antivirus`: Configures scanning of uploaded and downloaded files.

```hcl
gateway_settings = {
  tls_decrypt        = { enabled = true }
  protocol_detection = { enabled = true }
  activity_log       = { enabled = true }
  antivirus = {
    enabled_download_phase = true
    enabled_upload_phase   = true
    fail_closed            = false
  }
}

gateway_inspection_certificate = {
  validity_period_days = 1826 # 5 years
}
```

### Automated Root CA Lifecycle
Enabling TLS decryption without an active root CA certificate causes Cloudflare API error 400 (code 2211). Setting `gateway_inspection_certificate` has Cloudflare generate and activate a root CA for the account and, when `gateway_settings` is managed, points `gateway_settings.certificate.id` at it. Do not also set `certificate.id` - the plan fails if both are set.

Activation is asynchronous. Wait for the `inspection_certificate_binding_status` output to read `available`, distribute `inspection_certificate_pem` to all managed endpoints (via Microsoft Intune, Group Policy, or MDM) to prevent untrusted certificate warnings across user devices, and only then enable `tls_decrypt.enabled`, in a later change. Nothing renews the root: watch `inspection_certificate_expires_on`. Changing `validity_period_days` replaces it, creating the new root before destroying the old.

### Baseline Policies
The platform baseline is a catalogue of eight policies in `layers/gateway/locals.gateway.tf`, each opt-in by name through `gateway_baseline_policies` (empty by default). Selecting one whose input variable is empty fails the plan.

| Name | Pipeline | Action | Precedence | Reads |
|---|---|---|---|---|
| `block_security_threats` | `dns` | `block` | 10 | `gateway_security_categories` |
| `bypass_trusted_application_types` | `http` | `off` | 15 | `gateway_bypass_application_types` |
| `bypass_trusted_applications` | `http` | `off` | 20 | `gateway_bypass_applications` |
| `block_security_threats_http` | `http` | `block` | 30 | `gateway_security_categories` |
| `block_disallowed_content` | `dns` | `block` | 40 | `gateway_blocked_content_categories` |
| `block_disallowed_content_http` | `http` | `block` | 45 | `gateway_blocked_content_categories` |
| `block_dlp_matches` | `http` | `block` | 50 | `gateway_dlp_profile_keys`, `gateway_dlp_profile_ids` |
| `quarantine_risky_downloads` | `http` | `quarantine` | 60 | `gateway_quarantine_file_types` |

Category, application and application type names match case-insensitively, and one that does not resolve fails the plan. Applications (`app.ids`) and application types (`app.type.ids`) come from one Cloudflare catalogue but are resolved separately, so a type name such as `"Do Not Inspect"` goes in `gateway_bypass_application_types` or a policy's `match.application_types`, never in `applications`. Application types are HTTP-only. The API does not tell content categories from security categories, so a name put in the wrong variable resolves but never matches.

### Microsoft 365 Decryption Bypass
Certain enterprise applications (such as Microsoft 365 desktop clients) use certificate pinning and fail under TLS decryption. The platform baseline provides a preconfigured bypass rule:

```hcl
gateway_baseline_policies   = ["bypass_trusted_applications"]
gateway_bypass_applications = ["Microsoft 365"]
```

Cloudflare processes Do Not Inspect (`action = "off"`) rules before evaluating inspection-dependent policies. `restricted_actions = ["off"]` would refuse this baseline along with any tenant bypass.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `reserved_precedence_ceiling` | `100` | Reserves precedence 1 to 99 for platform baseline rules. Custom policies claiming lower precedence fail at plan time. |
| `restricted_actions` | `[]` | Actions no policy may use, baseline policies included. |
| `default_block_notification` | enabled, with a stock message | Added to every `block` policy that sets no notification of its own, baseline blocks included. |
| `default_untrusted_cert_action` | `"error"` | What an HTTP `allow` policy that sets nothing does with an origin whose certificate is invalid. |
| `allow_antivirus_fail_closed` | `false` | Fails the plan if antivirus `fail_closed` is enabled without explicit authorisation. Unscannable or oversized files are delivered rather than causing widespread unexplained download failures. |
| `allow_uninspected_http_policies` | `false` | Fails the plan if a `gateway_policies` HTTP rule other than `action = "off"` exists while `gateway_settings` is null or `tls_decrypt.enabled` is not true. Prevents false security assumptions where L7 rules would only apply to unencrypted HTTP. With `gateway_settings` managed, baseline HTTP rules are checked too. |
| `allow_dlp_payload_logging` | `false` | Fails the plan if a policy sets `settings.payload_log_enabled = true`, which records sensitive matching data in logs. |
| `allow_disabling_dnssec_validation` | `false` | Fails the plan if a policy sets `settings.insecure_disable_dnssec_validation = true`. |
| `allow_untrusted_certificate_pass_through` | `false` | Fails the plan if a policy, or `default_untrusted_cert_action`, uses `"pass_through"` for origins with invalid certificates. |

---

## Cloudflare WAN

The `wan` layer manages Magic WAN: IPsec and GRE tunnels connecting customer premises, data centres, and cloud VPCs to Cloudflare Anycast edge, optionally peering over BGP, alongside static routing.

```hcl
wan_ipsec_tunnels = {
  london_primary = {
    name                = "lon-ipsec-01"
    cloudflare_endpoint = "192.0.2.10"
    customer_endpoint   = "203.0.113.10"
    interface_address   = "10.252.0.0/31"
  }
  london_secondary = {
    name                = "lon-ipsec-02"
    cloudflare_endpoint = "192.0.2.10"
    customer_endpoint   = "203.0.113.11"
    interface_address   = "10.252.0.2/31"
  }
}

wan_static_routes = {
  london_lan_primary = {
    prefix     = "10.10.0.0/16"
    tunnel_key = "london_primary"
    priority   = 100
  }
  london_lan_secondary = {
    prefix     = "10.10.0.0/16"
    tunnel_key = "london_secondary"
    priority   = 200
  }
}
```

Two tunnels per prefix is the baseline: a prefix reachable over one tunnel fails the plan unless `allow_single_tunnel_prefixes` is set. GRE tunnels go in `wan_gre_tunnels`, with the same shape. Either kind can peer over BGP by setting `bgp_customer_asn` (and `bgp_extra_prefixes`). A static route names exactly one of `tunnel_key` or `nexthop`, and an IPv6 route takes its next hop from the tunnel's `interface_address6` (a `/127`). Interconnects (CNI) have no resource here; one can only be reached as a `nexthop`.

### Derived Next Hops
In a `/31` tunnel interface, Cloudflare occupies one IP address and the customer edge router occupies the other. Static routes must target the customer router as the next hop. The layer derives customer next-hop IP addresses automatically from `tunnel_key`, preventing configuration errors that route traffic into Cloudflare's own endpoint.

### Secrets Injection
IPsec Pre-Shared Keys (PSKs), and BGP MD5 keys where a tunnel peers, must never be stored in `.tfvars`. They are supplied as `TF_VAR_wan_ipsec_tunnel_psks` and `TF_VAR_wan_bgp_md5_keys`, which the plan step of `_terraform-run.yml` exports for the `wan` layer only, and only when set, from the `TF_VAR_WAN_IPSEC_TUNNEL_PSKS` and `TF_VAR_WAN_BGP_MD5_KEYS` secrets in `<account>-plan` - see [.github/workflows/README.md](../.github/workflows/README.md).

```bash
export TF_VAR_wan_ipsec_tunnel_psks='{"london_primary":"<32_char_secure_psk>"}'
```

Omitting a tunnel's PSK is valid: Cloudflare generates one that Terraform never sees, visible only in the dashboard. The plan fails for a PSK shorter than 16 characters, for a PSK keyed to anything but an IPsec tunnel, and for an MD5 key on a tunnel that sets no `bgp_customer_asn`.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `default_tunnel_health_check_*` | enabled, `mid`, `reply`, `unidirectional` | Health check for a tunnel that sets none. |
| `allow_tunnels_without_health_checks` | `false` | Fails the plan if a tunnel sets `health_check_enabled = false`, which removes automated failover. |
| `allow_single_tunnel_prefixes` | `false` | Fails the plan if a static route prefix is reachable over fewer than two distinct tunnels or next hops. BGP prefixes are not checked. |
| `allow_static_routes_to_unmanaged_nexthops` | `false` | Fails the plan if a hand-written `nexthop` is not the customer side of a tunnel declared here. |
| `allow_default_static_route` | `false` | Prohibits default `0.0.0.0/0` or `::/0` routes into site tunnels. |
| `allow_public_static_route_prefixes` | `false` | Restricts static routes to private RFC 1918, RFC 6598, or IPv6 ULA ranges. |

---

## Lists

The `lists` layer manages account-scoped Cloudflare Lists: reusable collections of IP addresses, CIDR blocks, ASNs, or hostnames referenced across WAF and firewall rules as `$name`.

```hcl
# accounts/account_a/lists.tfvars
account_lists = {
  global_ip_blocklist = {
    name         = "corp_global_ip_blocklist"
    kind         = "ip"
    description  = "Operationally managed IP blocklist"
    manage_items = false
  }
  partner_egress_ips = {
    name         = "partner_egress_ips"
    kind         = "ip"
    description  = "Trusted partner static egress ranges"
    manage_items = true
    items = [
      { ip = "198.51.100.0/24", comment = "Partner Primary DC" },
      { ip = "203.0.113.50/32", comment = "Partner Secondary Gateway" },
    ]
  }
}
```

A row sets exactly one of `ip`, `asn` or `hostname` (`{ url_hostname, exclude_exact_hostname }`), matching the list's `kind` - `ip` unless stated, and changing it replaces the list. A list `name` is 1 to 50 lowercase letters, digits and underscores, unique in the account, because a rule refers to it as `$name`.

### Operational vs Managed Items
- `manage_items = false` (the default): Terraform provisions and manages the list container itself. List items are added or removed dynamically via the Cloudflare dashboard, SIEM integrations, or SOC automated response scripts without triggering Terraform state drift. Rows supplied for such a list fail the plan rather than being silently ignored. The `list_ids_for_api_load` output gives each unmanaged list's ID, keyed by name; the loader itself is outside this repository.
- `manage_items = true`: Terraform manages list rows authoritatively. Any out-of-band changes are reverted on the next apply. Recommended for stable corporate address allocations. More rows than `max_managed_items` (200 unless stated), a row that does not match `kind`, and duplicate rows all fail the plan.

`lists` is applied in Tier 2 so that named list objects are established before `waf` rules reference them in Tier 3. The link is by name only: the WAF `block_listed_ips` baseline reads the list whose `name` equals `waf_ip_blocklist_name` in `waf.tfvars`.

---

## Rules

The `rules` layer manages zone-level traffic modification phases: Cache Rules (`http_request_cache_settings`), Transform Rules (`http_request_late_transform`), Origin Rules (`http_request_origin`), Single Redirects (`http_request_dynamic_redirect`), and Configuration Rules (`http_config_settings`).

```hcl
# accounts/account_a/prod/rules.tfvars
rule_policies = {
  primary = {
    zone_key = "primary"

    cache_rules = [
      {
        name        = "Cache anonymous static content"
        description = "Cache static assets ignoring query parameters for anonymous visitors"
        expression  = "not http.cookie contains \"session_id\""
        enabled     = true
        cache       = true
        cache_key = {
          custom_key = {
            query_string = { exclude = { all = true } }
          }
        }
      },
      {
        name       = "Bypass cache for authenticated API calls"
        expression = "http.request.uri.path contains \"/api/\""
        cache      = false
      },
    ]

    transform_rules = [
      {
        name       = "Strip untrusted client headers"
        expression = "true"
        enabled    = true
        headers = {
          "X-Forwarded-Host" = { operation = "remove" }
        }
      },
    ]

    origin_rules = [
      {
        name       = "Route legacy API to alternate backend"
        expression = "starts_with(http.request.uri.path, \"/api/v1/\")"
        enabled    = true
        origin = {
          host = "legacy-api.internal.example.com"
          port = 8443
        }
      },
    ]

    config_rules = [
      {
        # The zone runs strict, and this origin has no certificate for its name
        # yet. Remove the rule once it does.
        name       = "Temporary SSL full - app.example.com"
        expression = "http.host eq \"app.example.com\""
        ssl        = "full"
      },
    ]
  }
}
```

### Phase Evaluation Semantics
Rule evaluation behaviour differs by phase:
- **Cache Rules:** Cloudflare evaluates all matching rules and the **last** matching rule takes precedence. Broad caching rules should be placed first, followed by specific bypass exceptions.
- **Origin Rules:** Cloudflare evaluates rules in order and stops at the **first** match. Specific overrides must precede general rules.
- **Transform Rules:** request header changes only, in `http_request_late_transform`, after the security phases. A header set or removed here cannot influence a WAF rule, and a WAF rule cannot match on it; it changes only what the origin receives. URL rewrites and response header changes are not managed by this layer.
- **Configuration Rules:** every matching rule applies, and the **last** one wins for a setting two rules both set. A rule overrides the zone's own settings, which the `zones` layer owns, for the requests it matches and nothing else. Only `ssl` (`off`, `flexible`, `full`, `strict`) is supported so far. The use it exists for is one proxied hostname whose origin cannot yet present a certificate valid for its name, which `strict` answers with a 526: set that hostname to `full` rather than lowering the whole zone, and remove the rule once the certificate is valid. Only proxied hostnames are affected. A zone may hold 10 configuration rules on Free, 25 on Pro, 50 on Business and 300 on Enterprise.

Each module owns its phase's entry-point ruleset for the zone. Values in these rules reach state and plan output, so they must never hold a credential.

### Guardrails
- An enabled cache rule with `cache = true` whose expression mentions neither a cookie nor `authorization` fails the plan unless it sets `acknowledge_public_response = true`, because it would cache one visitor's response for the next. The first example rule passes only because it tests `http.cookie`.
- An enabled config rule with `ssl = "flexible"` or `ssl = "off"` fails the plan unless it sets `acknowledge_unencrypted_origin = true`, because the connection to the origin is then plain HTTP while a `flexible` visitor still sees a padlock. `full` is not gated, but it accepts any origin certificate, so keep it to the one hostname that needs it.
- Two `rule_policies` entries for the same zone fail the plan, as do a policy with no rules, a cache rule that sets nothing, a header operation with both or neither of `value` and `expression` (`remove` takes neither), an origin rule that sets none of `host_header`, `origin` and `sni`, and a config rule that sets no setting or an `ssl` outside `off`, `flexible`, `full` and `strict`.
- There is no plan-tier gate. The origin port and SNI overrides are Enterprise features, and on a lower plan Cloudflare rejects the whole origin ruleset at apply - the example's `port = 8443` included, on a `business` zone.
- A zone that already has an `http_request_dynamic_redirect` or `http_config_settings` entry point, made in the dashboard or by an earlier tool, has it imported rather than created over, because creating a second one fails with `20217`. The same apply replaces its rules with the policy's. Any rule that plan shows being removed is a live redirect or setting override made outside Terraform, so carry it into `redirect_rules` or `config_rules`, or confirm it is unwanted, before applying. See `layers/rules/imports.tf`.

---

## Bulk Redirects

The `bulk_redirects` layer manages high-volume URL redirection at the Cloudflare edge, executing redirects before requests reach origin servers or Worker invocations.

```hcl
# accounts/account_a/prod/bulk_redirects.tfvars
bulk_redirect_lists = {
  vanity_urls = {
    name         = "redirects_vanity_urls"
    description  = "Static marketing vanity redirects"
    manage_items = true
    items = [
      {
        source_url            = "example.com/legacy-docs"
        target_url            = "https://example.com/documentation"
        status_code           = 301
        preserve_query_string = true
      },
      {
        source_url            = "www.example.com/promo"
        target_url            = "https://www.example.com/promotions"
        status_code           = 302
        subpath_matching      = true
        preserve_path_suffix  = true
      },
    ]
  }
}

bulk_redirect_rules = [
  {
    list_key        = "vanity_urls"
    description     = "Apply vanity redirect list"
    scope_zone_keys = ["primary"]
  },
]
```

### Operational Considerations
- **Status Codes:** Use 302 (temporary) redirects during active testing or initial migration phases. Browsers cache 301 (permanent) redirects aggressively, making routing corrections difficult to propagate quickly. A row may use 301, 302, 307 or 308; one that states none gets `default_status_code`, 302.
- **Scope Restriction:** Scope redirect rules to specific zones using `scope_zone_keys` to limit blast radius. The layer needs no zone ID for this: each key becomes that zone's `domain_name` from `zones.tfvars`, matched as the host or any subdomain of it, and `scope_hostnames` adds exact hosts. A row whose source hostname is outside the zone inventory fails the plan unless `allow_hostnames_outside_zone_inventory` is set.
- **Rule Order:** `bulk_redirect_rules` is an ordered list, one rule per list, and the first redirect that matches wins. `enabled = false` stages or rolls back a list. The layer owns the account's single `http_request_redirect` entry-point ruleset, so nothing else may manage it, and its `scope.tf` (`deployment_scope = "single"`) fails any run where two folders of one account hold a `bulk_redirects.tfvars`. Lists for every environment's hostnames go in that one file.
- **Dataset Scalability:** `manage_items` defaults to `false`, and a managed list over `default_max_managed_items` (500) rows fails the plan. A larger dataset stays unmanaged and is loaded through the Lists API (`PUT .../rules/lists/<list_id>/items`) against the `list_id` in the `bulk_redirect_lists` output. This repository ships no loader for it: nothing in the pipeline loads redirect rows, whatever the output's description suggests.

A row's `source_url` is a hostname and path, with no scheme or query string; `target_url` is a full URL with its scheme; `preserve_path_suffix` needs `subpath_matching`; and duplicate sources fail the plan.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `default_manage_items` | `false` | Lists are containers only unless a list sets `manage_items = true`. |
| `default_max_managed_items` | `500` | Ceiling on the rows a managed list may hold. A list can set its own `max_managed_items`. |
| `default_status_code` | `302` | For a row that states none. The variable's own default is 301. |
| `default_preserve_query_string` | `true` | Cloudflare's own default is false. |
| `max_bulk_redirect_lists`, `max_bulk_redirect_rules` | `25`, `50` | Account ceilings, checked at plan time. |
| `allow_hostnames_outside_zone_inventory` | `false` | Fails the plan for a source hostname in no zone in `zones.tfvars`. |
| `allow_unreferenced_lists` | `false` | Fails the plan for a list no rule references. |

---

## Workers, KV & Queues

The `workers` layer manages Cloudflare Workers scripts, Workers KV namespaces, queues, script bindings, routes, custom domains, and cron triggers. It binds D1 databases but does not create them: those belong to the [`d1` layer](#d1).

```hcl
# accounts/account_a/prod/workers.tfvars
kv_namespaces = {
  config = {
    title = "account-a-config"
  }
}

worker_scripts = {
  security_headers = {
    name        = "account-a-security-headers"
    script_file = "headers/security_headers.js"

    bindings = [
      {
        name             = "CONFIG"
        type             = "kv_namespace"
        kv_namespace_key = "config"
      },
      {
        name        = "API_SECRET"
        type        = "secrets_store_secret"
        store_id    = "0123456789abcdef0123456789abcdef"
        secret_name = "telemetry-api-key"
      },
    ]

    routes = [
      {
        zone_key = "primary"
        pattern  = "example.com/*"
      },
    ]
  }
}
```

A Worker can also take `custom_domains = [{ zone_key = "primary", hostname = "api.example.com" }]` and `cron_schedules = ["*/30 * * * *"]`. A custom domain must sit inside its zone, must not also be a record in `dns.tfvars`, and cannot share a host with a route. A cron expression has five fields, runs in UTC, and needs a `scheduled()` handler in the script.

### Serverless State: Queues & D1 Bindings

Queues are declared in the same file as the Workers that use them, and D1 databases in `d1.tfvars`. Both are bound by logical key, so no account tree carries a database UUID or a queue ID.

```hcl
# accounts/account_a/prod/workers.tfvars - the same file as above: these Workers go in its one worker_scripts map
queues = {
  telemetry = {
    name = "account-a-telemetry"

    consumer = {
      worker_key            = "telemetry_processor"
      dead_letter_queue_key = "telemetry_dlq"

      settings = {
        batch_size       = 50
        max_wait_time_ms = 5000
        max_retries      = 3
        retry_delay      = 30
      }
    }
  }

  # Holding pen for batches that failed three times. Exempt from
  # allow_queues_without_consumer because another queue dead letters into it.
  telemetry_dlq = {
    name                     = "account-a-telemetry-dlq"
    message_retention_period = 1209600
  }
}

worker_scripts = {
  telemetry_processor = {
    name        = "account-a-telemetry-processor"
    script_file = "queues/telemetry_processor.js"

    bindings = [
      # Producer side: this Worker writes to the queue.
      { name = "TELEMETRY_QUEUE", type = "queue", queue_key = "telemetry" },
      # A key from d1.tfvars, resolved to the database's UUID by name.
      { name = "TELEMETRY_DB", type = "d1", d1_database_key = "telemetry" },
    ]
  }
}
```

- **Producer and consumer are declared in different places.** A producer is a `queue` binding on the Worker that writes; the consumer is declared on the queue, because Cloudflare gives a queue exactly one. A Worker may consume several queues, and any number of Workers may produce to one.
- **Ordering is derived, not declared.** A queue must exist before a Worker can bind it, and the Worker must exist before it can be named as that queue's consumer. The layer creates the queue from variables alone (`queue` module) and attaches the consumer separately, from the deployed Worker's name (`queue_consumer` module), so Terraform works out `queue -> Worker -> consumer` from the references without a `depends_on`. The consumer has to be its own module call: Terraform treats `module.queues[key]` as depending on everything inside that module, so a consumer inside it would leave the Worker waiting on itself.
- **A D1 binding is looked up, not created.** `d1_database_key` names an entry in `d1.tfvars`, which this layer is also given. Only databases a binding names are looked up (`d1_lookup.tf`), by exact name, without reading the `d1` layer's state. A database that is declared but not created yet fails the plan by name: apply `d1` first, which the pipeline does by running it a tier earlier.

### Architectural Standards
- **External Source Files:** each Worker is one ready-to-run JavaScript file under `deployment/layers/workers/scripts/` (`worker_source_dir`), named by `script_file` relative to that directory. It is uploaded unmodified: there is no bundling or TypeScript compile, and files it imports are not uploaded. Build a TypeScript or multi-file Worker first and commit the output. Script source code is not embedded directly in `.tfvars`.
- **Content Hashing:** the layer passes each script by path with its `filesha256()` as `content_sha256`. The source never enters state; the hash is what makes an edit show up in a plan.
- **Secrets Store Integration:** Production secrets are bound using Cloudflare Secrets Store references rather than plain-text environment variables, preventing credential exposure in Terraform state. The store and its secrets are created outside Terraform, in the dashboard or with wrangler; the account tree names the store by ID and the secret by name.
- **Workers KV Scalability:** Terraform manages at most `default_max_managed_kv_pairs` (500) pairs per namespace, from `pairs` or a `pairs_file`; a namespace can override it with `max_managed_pairs`, and going over fails the plan. A larger dataset goes in `layers/workers/data/bulk/`, and `kv-bulk-load.sh` loads it after every apply. See [data/kv/README.md](layers/workers/data/kv/README.md).
- **Data Planes Stay Out Of State:** KV pairs beyond configuration and queue messages are loaded or produced outside Terraform. The layer owns the container and the binding; the pipeline and the application own the contents.

### Guardrails

Set in `layers/workers/defaults.auto.tfvars`; an account can override one in its own `workers.tfvars`.

| Variable | Default | Effect |
| --- | --- | --- |
| `allow_inline_secret_text` | `false` | Fails the plan if a Worker carries a `secret_text` binding, which holds the literal secret in the variable file, the plan output and state. Use a `secrets_store_secret` binding instead. |
| `allow_unpinned_compatibility_date` | `false` | Fails the plan if a Worker has neither its own `compatibility_date` nor `default_compatibility_date`, which would pin its runtime to whenever it was last uploaded. |
| `allow_disabled_observability` | `false` | Fails the plan if a Worker's resolved `observability.enabled` is false. Turning off `logs_enabled` or `invocation_logs`, or sampling at 0, is not caught. Sample with `head_sampling_rate` where the concern is volume. |
| `allow_queues_without_consumer` | `false` | Fails the plan if a queue has nothing reading it. Producers keep succeeding while the backlog ages out at the retention period, with nothing raising an error. A queue another queue dead letters into is exempt. |
| `allow_queue_consumer_without_dead_letter_queue` | `false` | Fails the plan if a consumer has no dead letter queue, in which case a message that fails `max_retries` times is deleted with no copy to examine. |

### Governing defaults

| Setting | Default | Effect |
| --- | --- | --- |
| `default_compatibility_date` | `"2026-01-01"` | Pins every Worker that sets no date of its own, and is what satisfies `allow_unpinned_compatibility_date`. Bumping it redeploys all of those Workers in one plan. |
| `default_observability` | `enabled`, `logs_enabled` and `invocation_logs` all `true` | Merged field by field into each Worker's own `observability`. |
| `default_max_managed_kv_pairs` | `500` | Ceiling on the pairs Terraform manages per namespace. |
| `default_queue_message_retention_period` | `null` | Cloudflare's own default, 4 days. A queue may set 60 to 1209600 seconds. |
| `default_logpush`, `default_usage_model`, `default_placement_mode`, `default_compatibility_flags` | `false`, `null`, `null`, `[]` | Applied to a Worker that sets none of its own. |

The plan also fails, with no override, for a key that names nothing (`zone_key`, `kv_namespace_key`, `d1_database_key`, `queue_key`, a binding's or consumer's `worker_key`, `dead_letter_queue_key`), a D1 binding to a database that does not exist yet, a queue that dead letters into itself, a missing script or `pairs_file`, a route pattern or custom domain claimed by two Workers, and two Worker or queue names that differ only in case.

---

## D1

The `d1` layer manages D1 databases - Cloudflare's serverless SQLite - and applies their schema migrations after every apply. A Worker binds a database by key in the `workers` layer; this layer only creates it.

```hcl
# accounts/account_a/prod/d1.tfvars - read by the d1 and workers layers
d1_databases = {
  telemetry = {
    name                  = "account-a-telemetry"
    primary_location_hint = "weur"
  }
}
```

Each entry takes `name`, and optionally `primary_location_hint` (`wnam`, `enam`, `weur`, `eeur`, `apac`, `oc`), `jurisdiction` (`eu`, `fedramp`, `us`) and `read_replication_mode` (`auto`, `disabled`).

`d1.tfvars` is an inventory, like `zones.tfvars`: the pipeline gives it to both layers, so it must assign `d1_databases` and nothing else. A `d1`-only setting placed in it stops the file reaching `workers`, and every D1 binding then fails its plan. Override a default or guardrail below in a file of its own, such as `d1_settings.tfvars`.

### Architectural Standards
- **Own State, Own Token:** a `workers` apply redeploys scripts far more often than a database changes, and never has a database in its plan. Only this layer's token holds `D1:Edit`; the `workers` token needs `D1:Read` to resolve a name.
- **Applied Before Workers:** `d1` resolves no zone, so it is derived into tier 2, and `workers` into tier 3. A new database, and any migration added alongside it, exist before the Worker code that uses them is deployed. Write migrations so the Worker version already running keeps working against the new schema.
- **Schema Is Not Terraform's:** the layer owns the database; tables come from migrations. A migration is an ordered one-way change, which is not what a plan reconciling desired state does.

  Migrations live in the layer at `migrations/<database_key>/0001_initial_schema.sql`, keyed by the same logical key a binding uses. After every successful `d1` apply, [`d1-migrations.sh`](../.github/scripts/d1-migrations.sh) reads the `d1_databases` output, applies whatever has not run yet and records it in a `d1_migrations` table inside each database, so a re-run is a no-op. File names are validated before anything is applied, a directory naming a database the account does not declare fails the run, and a migration that removes data is called out in the log. See [migrations/README.md](layers/d1/migrations/README.md).
- **Existing Databases Are Adopted:** every declared name is looked up, and a database that already exists under it is imported rather than created again (`imports.tf`) - one made with `wrangler d1 create`, one this layer lost from state, or one the `workers` layer owned before this layer existed. No UUID is written anywhere; the import ID is built from the lookup. An adopted database must already have the declared `jurisdiction`, or the plan fails rather than replacing it.
- **Name and Jurisdiction Are Fixed at Creation:** changing either replaces the database, and a replaced D1 database is a new, empty one - read a plan proposing a replacement as a plan to lose the data, and export first. Renaming a key does the same. `primary_location_hint` only steers where a database is created, so a later change to it is ignored. `read_replication_mode` changes in place, though turning it off takes up to 24 hours to take effect.

### Guardrails

Set in `layers/d1/defaults.auto.tfvars`.

| Variable | Default | Effect |
| --- | --- | --- |
| `allow_replicated_d1_in_jurisdiction` | `false` | Fails the plan if a database restricted to a `jurisdiction` also has read replication on, which keeps a copy of the data in every supported region. |

### Governing defaults

| Setting | Default | Effect |
| --- | --- | --- |
| `default_d1_read_replication_mode` | `null` | Setting it to `"auto"` trips `allow_replicated_d1_in_jurisdiction` for every database with a `jurisdiction`. |
| `default_d1_primary_location_hint` | `null` | Applied to a database that sets none of its own. Cloudflare places it near where it is first written from. |

The plan also fails, with no override, for two entries sharing a name (case-insensitive), and for an existing database adopted under a different jurisdiction from the one declared.

### Moving from the `workers` layer

D1 databases were declared in `workers.tfvars` before this layer existed. The move keeps every database and every row:

1. Move the `d1_databases` block from `workers.tfvars` into a new `d1.tfvars` in the same folder, unchanged. Move any `default_d1_*` or `allow_replicated_d1_in_jurisdiction` override out of `workers.tfvars` into a file of its own; the `workers` layer no longer declares them.
2. Create the `<account>-d1-apply` environment with a `D1:Edit` token (`bootstrap-environments.sh` and `bootstrap-account-tokens.sh` both cover it). The `workers` token can drop to `D1:Read`.
3. Apply. `d1` runs first and adopts each existing database by name, with no change to it. `workers` then drops the databases from its own state through the `removed` block in `workers.tf`, which has `destroy = false`, and resolves each binding to the same UUID as before, so no Worker changes.

Read both plans before approving. The `d1` plan should show one import per database and nothing else - except, where `d1.tfvars` sets no `read_replication_mode`, an in-place change of the imported `read_replication` to null; set the mode the database already has (`"disabled"` unless somebody turned replicas on) to avoid it. The `workers` plan should say each database "will no longer be managed by Terraform, but will not be destroyed". A destroy or replacement of a `cloudflare_d1_database` in either is a reason to stop.

---

## Load Balancing

The `load_balancing` layer manages origin health monitors, origin pools, and zone-level load balancers.

```hcl
# accounts/account_a/prod/load_balancing.tfvars
load_balancers = {
  api_lb = {
    zone_key    = "primary"
    lb_hostname = "api.example.com"
    proxied     = true

    origins = [
      { name = "origin-primary", address = "203.0.113.10", weight = 1.0 },
      { name = "origin-secondary", address = "198.51.100.20", weight = 1.0 },
    ]

    health_check = {
      path = "/status" # every field left out takes default_health_check
    }
  }
}
```

Monitors and origin pools operate at account scope, whilst the load balancer hostname binding is scoped to the target zone. Hostnames must reside within the apex domain of the referenced `zone_key`.

Each entry creates one monitor, one pool named `<lb_hostname>-pool`, and one load balancer that uses that pool as both default and fallback. Traffic is split between origins by their `weight`; `steering_policy` chooses between pools, so with one pool it has nothing to choose, and left null it is Cloudflare's default failover. Optional per-entry fields: `session_affinity` (`none`, `cookie`, `ip_cookie` or `header`), `pool_minimum_origins`, `pool_notification_email`, and per-origin `port`, `header_host` and `enabled`.

`default_health_check` is `https`, `/healthz`, port 443, `GET`, expecting `2xx`, every 60 seconds with a 5-second timeout and 2 retries. A monitor switched to `type = "http"` keeps port 443 unless it sets its own. The plan fails for a duplicate `lb_hostname`, a `timeout` not shorter than `interval`, duplicate origin names, and a `pool_minimum_origins` above the origin count.

---

## Authenticated Origin Pulls

Authenticated Origin Pulls (AOP) is mutual TLS between the Cloudflare edge and the origin. The edge presents a client certificate on the origin connection, and an origin configured to verify it stops serving anything that did not arrive through Cloudflare - closing the hole that a WAF rule cannot, where an attacker who has learned the origin IP address connects to it directly and bypasses every edge control.

Managed by the `origin_pulls` layer, which calls the [`authenticated_origin_pulls`](https://github.com/CloudflareLandingZone/terraform-cloudflare-lz-authenticated-origin-pulls) module once per zone. It is split from `zones` for two reasons. Its state holds private keys, and putting them in the state that also owns every zone would make the most sensitive state in the repository the one most people need to plan against. And its token needs `SSL and Certificates:Edit` but must hold neither `Zone:Edit` nor `DNS:Edit` - an identity the origin trusts, combined with the ability to repoint a hostname, is a materially bigger prize than either alone.

### Two scopes

| Scope | Resource | What it covers |
|---|---|---|
| Zone-level | `cloudflare_authenticated_origin_pulls_settings`, `cloudflare_authenticated_origin_pulls_certificate` | Every hostname in the zone, on one certificate |
| Per-hostname | `cloudflare_authenticated_origin_pulls`, `cloudflare_authenticated_origin_pulls_hostname_certificate` | One hostname, on a certificate of its own |

Where both cover a hostname, Cloudflare applies the per-hostname association. That is what lets `api.example.com` hold a dedicated certificate its origin alone trusts, while the rest of the zone keeps the zone-level posture.

```hcl
origin_pulls = {
  primary = {
    enabled         = true
    certificate_key = "edge_client" # zone-wide; omit to use Cloudflare's default certificate

    hostnames = [
      { hostname = "api", certificate_key = "api_origin" },
      { hostname = "legacy", certificate_key = "api_origin", enabled = false },
      { hostname = "partner", certificate_id = "22222222-2222-2222-2222-222222222222" },
    ]
  }
}
```

A hostname is qualified against its zone, and one belonging to another zone fails the plan rather than being silently turned into `api.example.net.example.com`. Only a single label (`api`) or `@` (the apex) is qualified; a multi-label relative name such as `api.eu` is taken as written, and then fails as another zone's. Each hostname sets exactly one of `certificate_key` or `certificate_id`, and an `origin_pulls` key with no entry in `zones.tfvars` fails the plan. `enabled = false` parks an association without deleting it, which is the reversible way to take a hostname out.

### Cloudflare's default certificate identifies Cloudflare, not you

A zone that turns AOP on without uploading a certificate runs on the certificate the Cloudflare edge presents for **every** customer on the platform. An origin that trusts it therefore accepts anything proxied through any Cloudflare account, not only this one.

That is still a real filter in front of an origin that would otherwise accept traffic from anywhere, so it is allowed, and a single `check` warning names every zone using it. Where the origin is relied on to identify the tenant - a shared origin, a cardholder-data environment - upload a certificate of your own and set `certificate_key`. Setting `allow_shared_cloudflare_certificate = false` turns that warning into a failed plan for the whole account.

### Exporting the trust bundle to the origin

The layer's `origin_trust_bundles` output is the deliverable for whoever configures the origin: per zone, the PEM the origin's client-certificate trust store has to hold. In order, it carries Cloudflare's Origin Pull CA (only for a zone running on the default certificate), the zone certificate, then every per-hostname certificate uploaded here; `origin_trust_bundle_sources` lists which is which. Certificates only - no private key is ever output. A certificate referenced by `certificate_id` is in no bundle, and has to come from wherever it was uploaded.

Because the bundle is per zone, installing it at the origin of a hostname with a dedicated certificate makes that origin trust the zone's other certificates too. There, install only the hostname's own certificate.

Read the output from the `origin_pulls` apply job (see [Reading a layer's outputs](#reading-a-layers-outputs)). From a directory initialised against the layer's state, it is:

```bash
terraform -chdir=deployment/layers/origin_pulls output -json origin_trust_bundles \
  | jq -r '.primary' >cloudflare-client-ca.pem
```

```nginx
# NGINX, and the NGINX ingress controller's server-snippet
ssl_client_certificate /etc/nginx/cloudflare-client-ca.pem;
ssl_verify_client on;
```

For Azure Application Gateway, upload the same file as a Trusted Client Certificate on an SSL profile and attach that profile to the listener. Both verify the chain only; neither checks *which* certificate was presented, so a bundle holding more than one accepts any of them.

### Order of operations

Applying this layer changes what Cloudflare **sends**. It does not make the origin ask for anything, and nothing in this state can see whether the origin has been changed.

1. Apply `origin_pulls`.
2. Take the bundle out of `origin_trust_bundles` and install it at the origin.
3. Switch the origin to require a client certificate.

Doing 3 before 1 fails every request in between. Removing a certificate runs the same sequence backwards: stop requiring it at the origin first.

### Secrets Injection

Certificate material never goes in `.tfvars`. It is supplied at plan time, keyed by certificate, from the `<account>-plan` environment's `TF_VAR_ORIGIN_PULL_CERTIFICATES`:

```bash
# One entry per certificate_key the account tree names - edge_client and api_origin in the example above
jq -n \
  --rawfile ec edge.crt --rawfile ek edge.key \
  --rawfile ac api.crt --rawfile ak api.key \
  '{edge_client: {certificate: $ec, private_key: $ek}, api_origin: {certificate: $ac, private_key: $ak}}' \
  | gh secret set TF_VAR_ORIGIN_PULL_CERTIFICATES --repo <owner/repo> --env <account>-plan
```

PEM is line-structured and a value flattened to one line is rejected by Cloudflare, which is why the keys are read with `--rawfile` rather than pasted. The plan fails for a `certificate_key` naming material that was not supplied, and for supplied material nothing refers to - an unused private key in state is one nobody rotates and nobody misses.

Self-signed is normal here: the origin is told to trust this certificate itself, so there is nothing for a public CA to add. Cloudflare does not renew an uploaded certificate, and an expired one fails every origin connection it covers, so watch `expires_on` in the `certificates` output.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `default_zone_level_enabled` | `false` | Zone-level AOP is opt-in per zone rather than inherited. |
| `allow_shared_cloudflare_certificate` | `true` | Permits a zone to run on Cloudflare's default certificate, with one `check` warning naming every such zone. `false` fails the plan instead. |
| `cloudflare_origin_pull_ca_certificate` | `null` | Uses the copy vendored at `layers/origin_pulls/ca/`. See that directory's README to refresh it. |

### Out of Scope

Edge mTLS in the other direction - client certificates presented *by visitors to Cloudflare*, through API Shield or an Access mTLS policy - is a different resource family (`cloudflare_mtls_certificate`, `cloudflare_zero_trust_access_mtls_certificate`) and is not managed here. The zone's SSL mode, which has to be `full` or `strict` for any of this to apply, belongs to the `zones` layer.

---

## Certificates

Edge and origin TLS certificates, managed by the `certificates` layer, which calls the [`certificates`](https://github.com/CloudflareLandingZone/terraform-cloudflare-lz-certificates) module once per zone. Five things, each optional per zone, and a zone or part left out is left as Cloudflare has it:

| Part | Resource | What it is |
|---|---|---|
| `universal_ssl` | `cloudflare_universal_ssl_setting` | The free edge certificate for the apex and first-level wildcard. Normally left alone; disable only once something else covers every hostname. |
| `total_tls` | `cloudflare_total_tls` | A certificate ordered automatically for every proxied hostname Universal SSL does not cover. Needs Advanced Certificate Manager and a full DNS setup. |
| `certificate_packs` | `cloudflare_certificate_pack` | Advanced certificates (Advanced Certificate Manager): chosen hostnames, CA, validity and validation method. |
| `custom_certificates` | `cloudflare_custom_ssl` | A certificate you bought elsewhere, uploaded with its private key. Business and Enterprise. |
| `origin_ca_certificates` | `cloudflare_origin_ca_certificate` | A certificate for the origin server, signed by Cloudflare's Origin CA and trusted by the Cloudflare edge only. |

It is split from `zones` for the same reasons as `origin_pulls`: its state can hold custom certificate private keys, and its token needs `SSL and Certificates:Edit` without `Zone:Edit` or `DNS:Edit`. It is split from `origin_pulls`, which holds the same grant, because what visitors are shown and what the origin is shown are reviewed by different people. Cloudflare has no narrower permission group, so either token can do the other's job; the split buys a separate environment and reviewer list, not a smaller blast radius.

```hcl
# accounts/account_a/prod/certificates.tfvars
certificates = {
  primary = {
    certificate_packs = {
      edge = { hosts = ["www", "*"] } # apex added; Google, 90 days, TXT by default
    }

    total_tls = { enabled = true }

    origin_ca_certificates = {
      origin = {
        hostnames    = ["@", "*"]
        request_type = "origin-ecc"
        csr          = <<-EOT
          -----BEGIN CERTIFICATE REQUEST-----
          ...
          -----END CERTIFICATE REQUEST-----
        EOT
      }
    }

    custom_certificates = {
      www = { certificate_key = "www_2027" } # material from TF_VAR_CUSTOM_CERTIFICATES
    }
  }
}
```

Hostnames are qualified against the zone as in `origin_pulls`: `@` is the apex, `*` the first-level wildcard, a single label is prefixed to the zone, and anything else must end in the zone's domain or the plan fails.

### Advanced certificate packs and Total TLS

Both need [Advanced Certificate Manager](https://developers.cloudflare.com/ssl/edge-certificates/advanced-certificate-manager/), a paid add-on bought outside Terraform; without it the apply fails. A pack always includes the zone apex, because Cloudflare requires it, and holds at most 50 names. A pack cannot be changed once ordered, so any edit replaces it; the replacement is ordered before the old pack is deleted, so the hostnames stay covered while it validates.

On a full DNS setup Cloudflare publishes the TXT validation records itself. On a partial (CNAME) setup somebody has to publish the records in the `certificate_packs` output at the authoritative DNS provider, or the pack stays in `pending_validation`. Cloudflare renews packs itself.

Terraform cannot delete the Total TLS setting or the Universal SSL setting. Removing either from the account tree leaves it as last applied, so turn Total TLS off with `enabled = false`, and turn Universal SSL back on with `universal_ssl = true`.

### Disabling Universal SSL

`universal_ssl = false` removes the Universal certificate from the edge, and any hostname with no other valid certificate fails every new TLS handshake. The plan refuses it on a zone with no certificate pack or custom certificate in this layer, but it cannot tell whether those cover every hostname. Apply the pack first, wait for `active` in the `certificate_packs` output, then disable Universal SSL in a separate pull request.

### Origin CA certificates

An Origin CA certificate is for the origin server, not the edge. Only the Cloudflare edge trusts it, so it works for proxied hostnames on SSL mode `full` or `strict`, and a visitor who reaches the origin directly or through a DNS-only record sees an untrusted certificate.

The layer takes a CSR, not a key. Generate the key and CSR on the origin, so the private key never leaves it and never passes through Terraform, its state or the pipeline:

```bash
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -keyout origin.key -out origin.csr -subj "/CN=example.com"
```

A CSR is public, so it is committed in `certificates.tfvars`. The plan fails if a `PRIVATE KEY` block is pasted by mistake, but by then the key is already in your working copy. Treat it as compromised and generate a new one. After apply, the signed certificate is in the `origin_ca_certificates` output:

```bash
terraform -chdir=deployment/layers/certificates output -json origin_ca_certificates \
  | jq -r '.primary.origin.certificate' >origin.pem
```

An issued certificate cannot be changed, and deleting one revokes it while the origin is still serving it. So the module treats an issued certificate as fixed: a change to `csr`, `hostnames` or `request_type` on an existing key fails the plan instead of replacing it. A change to `requested_validity` alone is ignored. To rotate:

1. Add a new entry under a new key (`origin_2027`) and apply.
2. Install the new certificate and its key on the origin.
3. Remove the old entry and apply. This revokes the old certificate.

Cloudflare sends no expiry notice for Origin CA certificates. The layer defaults to 365 days rather than Cloudflare's 15 years, so that a leaked origin key stops being useful within a year; watch `expires_on` in the output.

### Custom certificates

Business and Enterprise only. The plan reads each zone's custom certificate quota from Cloudflare (0 on Free and Pro) and fails if the account tree asks for more. `certificate_key` names an entry in the `<account>-plan` environment's `TF_VAR_CUSTOM_CERTIFICATES`; the certificate and key never go in `.tfvars`:

```bash
jq -n --rawfile cert www.crt --rawfile key www.key \
  '{www_2027: {certificate: $cert, private_key: $key}}' \
  | gh secret set TF_VAR_CUSTOM_CERTIFICATES --repo <owner/repo> --env <account>-plan
```

`www.crt` is the leaf followed by its intermediates. The plan fails for a `certificate_key` with no material and for material nothing refers to. The private key lands in the saved plan and in this layer's state in plain text, so anyone with either can serve the zone's hostnames as the zone.

Cloudflare does not renew an uploaded certificate. New material replaces the certificate, uploading the new one before deleting the old, so a rotation needs one free slot in the quota; without one the upload fails and the old certificate stays. A zone has one `legacy_custom` slot, so a legacy certificate cannot be rotated this way.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `default_certificate_authority` | `"google"` | CA for a pack that does not name one. |
| `default_validation_method` | `"txt"` | The one method that also covers wildcards, needs no origin change, and is published automatically on a full setup. |
| `default_validity_days` | `90` | The one period every CA offers. Cloudflare renews packs itself. |
| `default_bundle_method` | `"ubiquitous"` | Custom certificate chain most likely to verify on old clients. |
| `default_origin_ca_validity_days` | `365` | Bounds how long a leaked origin key is useful. Cloudflare's own default is 5475 days. |

### Out of Scope

Keyless SSL, custom hostnames for SaaS (Cloudflare for SaaS), Advanced Certificate Manager's per-hostname cipher suites and minimum TLS version, and mTLS client certificates presented by visitors. The zone's SSL mode, minimum TLS version and TLS 1.3 belong to the `zones` layer, and certificates the edge presents to the origin to `origin_pulls`.

### Not yet verified against a live account

The guardrails were proven by offline plans against provider 5.23.0 with a stubbed zone lookup and a hand-written state. Three behaviours rest on the provider schema and Cloudflare's documentation rather than on an apply:

- That the API returns an Origin CA certificate's `csr` and `hostnames` in a form the immutability check accepts. It ignores whitespace, order and case; any other difference would fail every plan after the first apply.
- That the custom certificate quota is populated in `data.cloudflare_zone` on every plan. Where it is null the check is skipped and Cloudflare enforces it at apply instead.
- That the CA validity table above (Let's Encrypt 90 days only, Google 14/30/90, SSL.com 14/30/90 and 365 on Enterprise) still matches Cloudflare's [certificate authorities reference](https://developers.cloudflare.com/ssl/reference/certificate-authorities/).

---

## Turnstile

The `turnstile` layer manages Cloudflare Turnstile widgets: the CAPTCHA replacement a form embeds, and the secret its backend validates the resulting token with. A widget is account-scoped and attached to no zone - the hostname list is free text, so a widget may legitimately name a domain this account does not hold, and Cloudflare will not warn when a hostname is wrong. The widget simply refuses to render on the page that embeds it.

```hcl
# accounts/account_a/prod/turnstile.tfvars
turnstile_widgets = {
  primary = {
    name = "Primary site (example.com)"
    domains = [
      "example.com",
    ]
    mode = "managed"
  }
}
```

A hostname covers itself and every subdomain, so `example.com` also serves `www.example.com` - and listing `www.example.com` does *not* serve the apex. For that reason the plan fails for an apex and its subdomain in the same widget, and for the same hostname in two widgets. It also fails for a hostname that is not a plain FQDN - a scheme, port, path or wildcard - and for two widgets whose `name` differs only in case.

### The sitekey is the handover, and Terraform cannot complete it

A widget is two keys. The sitekey is public and belongs in the page; the secret is sent by the backend to `/siteverify`. This layer creates the widget and holds both, but it does not manage the page or the backend, so nothing here can tell whether a widget protects anything at all. Read `turnstile_sitekeys` after an apply (see [Reading a layer's outputs](#reading-a-layers-outputs)) and hand each value to whoever owns the page.

That asymmetry is also why a replacement is an outage rather than a diff. Updating a widget in place - hostnames, mode, branding - keeps the sitekey and live pages keep working. Replacing one issues a *new* sitekey while every page still carries the old one, and every challenge fails until those pages are redeployed. A `region` change, a key rename and an apply against an empty state all replace. Read any plan on this layer for "must be replaced" before approving it.

### Adopting widgets that already exist

If widgets are already in the account - and for Turnstile they usually are, because a widget is created in the dashboard the moment somebody protects a form - adopt them rather than letting this layer create duplicates. Map each widget's key to its existing sitekey in `turnstile_widget_import_ids`, in that account's `turnstile.tfvars`, and `layers/turnstile/imports.tf` imports it (import id: `<account_id>/<sitekey>`). That file carries the API query that lists them; see it before the first apply. The IDs never go in `imports.tf` itself: every account runs the same layer code.

### Secrets

Nothing is injected into this layer: Cloudflare issues the secret, and Terraform records what the API returned, so **this layer's state holds every widget's secret key in plain text**. Anyone holding it can forge a passing `/siteverify` response for any form the widget protects, and it cannot be rotated in place - a new secret means a new widget, and a new widget means a new sitekey. The secret is deliberately not re-exported as a root output; it lives in `module.turnstile`. Read one from state when handing it over - from a directory initialised against the layer's state:

```bash
terraform show -json | jq -r '.values.root_module.child_modules[]
  | select(.address == "module.turnstile") | .resources[]
  | select(.type == "cloudflare_turnstile_widget" and .index == "primary") | .values.secret'
```

Treat a leak of this state, or of a saved plan of this layer, as a compromise of every protected form. The shared `<account>-plan` token, which carries every Read group and has no reviewer gate, can read every widget's secret as well.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `default_widget_mode` | `"managed"` | Cloudflare decides, and asks for a click only when it needs one. The mode that fails visibly. |
| `default_widget_region` | `"world"` | `"china"` is a separate widget network and is fixed at creation, so it is never a silent default. |
| `max_domains_per_widget` | `200` | Cloudflare's Enterprise ceiling, enforced before the API sees the widget. Every other plan allows 10, so on a non-Enterprise account set `max_domains_per_widget = 10` in its `turnstile.tfvars`, or 11 to 200 hostnames pass the plan and fail the apply. |
| `allow_offlabel_widgets` | `false` | Removing Cloudflare branding is a contractual and design decision, so it takes a pull request that says why. |
| `invisible_mode_privacy_addendum_accepted` | `false` | Invisible mode tells the visitor nothing, which is why Cloudflare requires its privacy addendum first. |

### Out of Scope

Embedding the sitekey, calling `/siteverify`, and storing the secret in the backend all happen outside this repository. Pre-clearance interacts with the WAF challenge that the issued `cf_clearance` cookie satisfies, but the rule itself belongs to the `waf` layer.

---

## Pages

The `pages` layer manages Cloudflare Pages projects - static and Jamstack front ends - through the [`pages_project`](https://github.com/CloudflareLandingZone/terraform-cloudflare-lz-pages-project) module, once per project. It declares the project, its Git source and branch deployment rules, its per-environment bindings and env vars, and its custom domains, including the proxied CNAME behind each. It is its own layer rather than part of `workers`: Pages has its own permission group, and the token that can change what a site serves should not also be able to rewrite the Workers in front of the API that site calls.

```hcl
# accounts/account_a/prod/pages.tfvars
pages_projects = {
  docs_site = {
    name = "account-a-docs"
    source = {
      type      = "github"
      owner     = "example-org"
      repo_name = "docs"
    }
    build          = { build_command = "npm run build", destination_dir = "dist" }
    custom_domains = [{ hostname = "docs.example.com", zone_key = "primary" }]
  }

  admin_portal = {
    name              = "account-a-admin"   # Direct Upload: no `source`
    access_protection = "all"
    production        = { secret_names = ["SESSION_SECRET"] }
    custom_domains    = [{ hostname = "admin.example.com", zone_key = "primary" }]
  }
}
```

A project with a `source` builds on Cloudflare from GitHub or GitLab. Cloudflare's Git app must already be installed on the owner with access to the repository, and Terraform cannot install it. A project without one is **Direct Upload**: this layer creates it, and deployments arrive from `wrangler pages deploy` in the application's own pipeline. Either way, **this layer does not deploy anything**. A newly created project serves nothing until its first deployment lands.

### Custom domains need a DNS record, and the API does not create it

Adding a custom domain through the API - unlike the dashboard - does not write its DNS record, so the domain sits at `pending` and no certificate is issued. Give each custom domain a `zone_key` and this layer writes a proxied CNAME to the project's real pages.dev hostname. Without one, the plan fails unless `allow_unmanaged_pages_hostnames` is set, for a record genuinely managed elsewhere. A custom domain must sit inside the zone its `zone_key` names and belongs to one project only, and two projects cannot share a `name` - each fails the plan. A custom domain must not also be a record in `dns.tfvars`; nothing checks that, because neither layer can see the other's records.

### Access: the pages.dev hostname is the bypass

Protecting an internal portal is a `zerotrust` change, made with that layer's token. This layer has no Zero Trust scope, so it cannot write or check an Access application. What it does is work out which hostnames one has to cover, and publish them in the `pages_access_applications` output, shaped as `access_applications` entries for `zerotrust.tfvars`. Copy each entry under the same key (`pages_<project key>`) and add `policy_keys`.

That list is the reason the output exists. Every project also answers on its own `<project>.pages.dev` hostname and every preview on `*.<project>.pages.dev`, and neither is covered by an Access application on the custom domain. The wildcard does not match the bare hostname either. (`<project>.pages.dev` here is the whole hostname the `pages_projects` output gives as `subdomain`.) So:

| `access_protection` | Hostnames in the hand-over | Use for |
|---|---|---|
| `previews` (default) | `*.<project>.pages.dev` | A public site whose unreleased branches should not be |
| `all` | every custom domain, `<project>.pages.dev`, `*.<project>.pages.dev` | An internal admin portal or dashboard |
| `none` | nothing | Only with `allow_unprotected_previews`, or on a Git project with `source.preview_deployment_setting = "none"`. A Direct Upload project always counts as publishing previews, because `wrangler pages deploy --branch` makes one |

The subdomain is read from the project after apply, not built from its name. pages.dev is one namespace across every Cloudflare account, and a name somebody else already holds is given a random suffix. Re-read the output after any apply that changes a project's custom domains: the `zerotrust` entry is a copy, and a hostname added here and not there is served without a login.

### Secrets and the browser

Plain `env_vars` are readable in the dashboard, the API and every plan of this layer. A secret is listed by name under `secret_names` and its value arrives in `TF_VAR_PAGES_PROJECT_SECRETS` in the `<account>-plan` environment - see [VARIABLES_AND_SECRETS.md](../VARIABLES_AND_SECRETS.md). The plan fails for a declared secret with no value, or a value no project declares.

Both kinds of variable reach the build as well as Functions. A framework that inlines variables with a public prefix (`VITE_`, `NEXT_PUBLIC_`, `PUBLIC_`, `REACT_APP_`, `GATSBY_`, `NUXT_PUBLIC_`, `EXPO_PUBLIC_`, `VUE_APP_`, `STORYBOOK_`) writes the value into the JavaScript every visitor downloads, whatever type it was stored as. The plan refuses a secret under such a name outright, in any case, and refuses a plain variable whose name looks like a credential unless `allow_credential_like_plain_env_vars` is set.

**This layer's state holds every secret value in plain text.** Cloudflare never returns a secret once set, but Terraform records what it sent.

`production` and `preview` are configured separately and preview inherits nothing. A preview is built from any branch, so it should not be handed production's bindings or secrets by default.

### Adopting projects that already exist

A project name is unique per account, so applying against a project created in the dashboard fails rather than duplicating it. To adopt one, list it in that account's `pages.tfvars`: the project key in `pages_project_import_keys`, its existing custom domains in `pages_domain_import_hostnames`, and the record ID of each CNAME that already exists for one in `pages_dns_record_import_ids`. `layers/pages/imports.tf` builds the import ids from what `pages.tfvars` declares (`<account_id>/<project_name>`, `<account_id>/<project_name>/<hostname>`, `<zone_id>/<record_id>`) and carries the API query that lists the projects. A project with secret env vars cannot be imported; remove the secrets, import, then let this layer set them again. Skip the CNAME and the apply tries to create a second record, which the API refuses.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `default_production_branch` | `"main"` | For a project that does not state one. |
| `default_preview_deployment_setting` | `"all"` | Every pushed branch gets a preview - which is why the next default matters. |
| `default_access_protection` | `"previews"` | Previews are listed in the Access hand-over unless a project says otherwise. |
| `allow_unprotected_previews` | `false` | A project publishing previews with `access_protection = "none"` fails the plan. |
| `allow_unmanaged_pages_hostnames` | `false` | A custom domain with no `zone_key` fails the plan, because nothing would create its record. |
| `allow_credential_like_plain_env_vars` | `false` | A plain env var whose name contains `SECRET`, `TOKEN`, `PASSWORD`, `PASSWD`, `API_KEY`/`APIKEY`, `PRIVATE_KEY`/`PRIVATEKEY` or `CREDENTIAL` - anywhere in the name, in any case - fails the plan. |

### Known gaps

- The API may return defaults for `deployment_configs` fields this layer leaves unset, which shows as drift on the plan after the first apply. Pin the field in `pages.tfvars` if it does.
- Unicode (IDN) custom domains are rejected. Punycode passes, but only without a `zone_key` - with one it fails the in-zone check, because `zones.tfvars` holds the Unicode zone name - so on an IDN zone a custom domain needs `allow_unmanaged_pages_hostnames` and a CNAME managed elsewhere.
- `web_analytics_token`, Durable Object, Hyperdrive, AI, Vectorize and mTLS bindings are not exposed yet, nor are `analytics_engine_datasets`, `browsers`, `limits`, `usage_model` or `build_image_major_version`.

---

## AI Gateway

The `ai_gateway` layer manages Cloudflare AI Gateway through the [`ai_gateway`](https://github.com/CloudflareLandingZone/terraform-cloudflare-lz-ai-gateway) module, once per gateway. A gateway is a proxy between an application and its AI providers: it logs, caches, rate limits and applies DLP, guardrails and spend limits to every request sent through it, and its dynamic routes choose a model per request. It is account-scoped and attached to no zone - a client reaches it by URL - so the layer reads nothing and nothing reads it.

```hcl
# accounts/account_a/prod/ai_gateway.tfvars
ai_gateways = {
  support_assistant = {
    gateway_id = "support-assistant"
    cache      = { ttl = 300 }
    rate_limit = { limit = 600, interval = 60, technique = "sliding" }
    guardrails = { prompt = { prompt_injection = "BLOCK", hate = "FLAG" } }
    routes = {
      support-default = {
        elements = {
          start   = { type = "start", outputs = { next = "primary" } }
          primary = { type = "model", provider = "openai", model = "gpt-5-mini", retries = 1, timeout = 30000, outputs = { success = "end" } }
          end     = { type = "end" }
        }
      }
    }
  }
}
```

### The endpoint is the handover, and Terraform cannot complete it

A gateway does nothing until an application's base URL points at it. `ai_gateway_endpoints` (see [Reading a layer's outputs](#reading-a-layers-outputs)) gives both forms: `base`, which takes the provider's path segment and its own API path (`<base>/openai/chat/completions`), and `openai_compat`, the OpenAI SDK base URL, where the model is `<provider>/<model>` or `dynamic/<route>`. Hand them to whoever owns the application.

Every gateway is authenticated by default: requests must carry `cf-aig-authorization: Bearer <token>`, with a Cloudflare API token holding `AI Gateway Run`. This layer does not create that token - it is the application's credential - and Cloudflare cannot scope one to a single gateway, so any Run token can use every gateway on the account, BYOK keys included. `authentication = false` fails the plan unless `allow_unauthenticated_gateways` is set: the account ID and gateway ID in the URL are not secrets, so an unauthenticated gateway serves anyone who guesses the second. Routes, BYOK and Zero Data Retention need authentication on regardless, and the plan says so.

### Logs are prompts

`collect_logs` is on by default, as it is at Cloudflare, and a log is the full prompt and response of every request, kept with no time limit until `log_storage.max_logs` rotates it. Any token with `AI Gateway Read` can read them - including the shared `<account>-plan` token, which carries every Read group - and this layer's apply token can read and delete them. Cloudflare has no grant that reads a gateway's settings without its logs. For a gateway in front of anything sensitive, set `collect_logs = false`, or keep the data out with `dlp_policies`. `zero_data_retention` is not a logging switch: it only sends Unified Billing traffic to OpenAI and Anthropic endpoints that do not retain it.

### A new gateway may need a second apply

Cloudflare's create call does not take `dlp_policies`, `guardrails` or `spend_limits`; only its update call does. Provider 5.23 sends them on create regardless. If the API drops them, the gateway comes up without them - DLP and guardrails still recorded as applied, spend limits possibly failing the apply as an inconsistent result - and the next plan's refresh shows them as a change. The apply after that is the one that turns them on. Plan again after creating a gateway that declares any of the three, and apply what it shows, before pointing a client at it.

### Dynamic routes

A route is a graph of elements - `start`, `conditional`, `rate`, `model`, `end` - declared as a map keyed by element ID, each element's `outputs` naming the element that runs next. The plan checks the graph: one start, at least one end, no dangling or self-referencing outputs, nothing pointing back at the start, and no element other than the start that no output points at. It does not check that every element is reachable from the start, or that the graph has no cycle. Percentage splits are not supported; the provider cannot represent their outputs.

The API changes a route's elements by creating a new version and deploying it, and provider 5.23 only ever updates a route's name. So **any element change replaces the route**: it is deleted and recreated under the same name. Clients call it by name, as `dynamic/<name>`, so nothing needs redeploying, but requests to it fail for the seconds in between. Cloudflare's docs expect the providers a route calls to have BYOK keys stored on the gateway; adding those is outside Terraform.

### Adopting gateways that already exist

A gateway ID is unique per account, so applying against one created in the dashboard fails rather than duplicating it. To adopt them, list the gateway keys in `ai_gateway_import_keys` and the routes in `ai_gateway_route_import_ids`, in that account's `ai_gateway.tfvars`; `layers/ai_gateway/imports.tf` imports them (`<account_id>/<gateway_id>` and `<account_id>/<gateway_id>/<route_id>`) and carries the API queries. A gateway's import id is built from its declared `gateway_id`, so it cannot import one gateway and then replace it. Read that file first: spend limit rules must keep their existing IDs as their keys, a route must be imported only with its elements copied exactly, and a gateway switched to Unified Billing in the dashboard is switched back by the first apply that changes it. An adopted gateway that already uses BYOK must also set `secrets_store_id`, or the apply unlinks its store - that one is in the variable's description in the `ai_gateway` module, not in `imports.tf`. `default` is the gateway Cloudflare creates on its own, and on most accounts it has to be imported rather than declared.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `default_authentication` | `true` | Callers need a token with `AI Gateway Run`. |
| `default_collect_logs` | `true` | Cloudflare's default, and what analytics and Logpush are built on. Logs are full prompts and responses. |
| `default_log_storage` | `10000000`, `DELETE_OLDEST` | What the API gives a gateway that states neither. `STOP_INSERTING` stops recording, and Logpush exporting, at the cap. Workers Free holds 100000 logs per account. |
| `max_ai_gateways` | `20` | Cloudflare's Workers Paid ceiling, enforced before the API sees it (10 on Workers Free). |
| `allow_unauthenticated_gateways` | `false` | A gateway with `authentication = false` fails the plan. |

### Known gaps

- Nothing here has been applied to a live account. Every guardrail has been fired and every resource planned offline against provider 5.23.0; how the API treats each field on the first real apply has not been seen.
- `otel` and `stripe` are not managed. OTel exports every prompt and completion to a third-party collector and needs a credential; Stripe is undocumented beyond its API schema.
- BYOK provider keys and provider configs have no Terraform resource (cloudflare/terraform-provider-cloudflare#7332), and the Logpush job for the AI Gateway dataset has no dataset value in the provider. Both are dashboard steps.
- `workers_ai_billing_mode` can only be `postpaid` on provider 5.23 (#7331), and `log_classification` and `byok_only` do not exist in it yet. All need a provider bump.
- The unit of a spend limit's `window` is not documented by Cloudflare. Verify it against a rule created in the dashboard before relying on one.

## Notifications

The `notifications` layer manages Cloudflare Notifications through the [`notifications`](https://github.com/CloudflareLandingZone/terraform-cloudflare-lz-notifications) module: the policies that decide which events - a Universal SSL failure, an HTTP DDoS attack, an origin error spike, a Cloudflare incident - are sent where, and the webhook destinations they send to. It is account-scoped, as Cloudflare's alerting is: a policy about a zone names the zone in its filters rather than being attached to it, so the layer reads a zone only for a policy that names a `zone_key`. Account-wide policies go in the account folder's `notifications.tfvars`; a policy that names a `zone_key` goes in the environment that owns the zone. A webhook is declared in the folder whose policies use it, and Cloudflare keeps one destination per name, so two folders give their webhooks different names.

```hcl
# accounts/account_a/prod/notifications.tfvars
notification_webhooks = {
  prod_receiver = {
    name = "Prod alert receiver" # not "Ops alert receiver", which the account folder's file uses
    url  = "https://alerts.example.com/cloudflare/prod"
  }
  # The URL is the credential, so it arrives in TF_VAR_NOTIFICATION_WEBHOOK_SECRETS
  prod_slack = { name = "Prod Slack" }
}

notification_policies = {
  universal_ssl = {
    name             = "Universal SSL events (prod)"
    alert_type       = "universal_ssl_event_type"
    zone_keys        = ["primary"]
    email_recipients = ["noc@example.com"]
    webhook_keys     = ["prod_receiver", "prod_slack"]
  }
}
```

A policy is one `alert_type` sent to any mix of `email_recipients`, `webhook_keys` (webhooks this layer declares), `webhook_ids` (webhooks managed elsewhere) and `pagerduty_ids`, and the plan fails for a policy that reaches none of them. `zone_keys` becomes the `zones` filter; every other filter goes in `filters` by the name the API uses, and `filters.zones` itself is refused so that no zone ID is committed. The module validates `alert_type` and filter names against provider 5.23's lists. It cannot validate entitlement: many alert types need a plan or product the account may not have, and Cloudflare refuses those at apply.

### A webhook URL can be the credential

A Slack, Discord, Google Chat, Feishu or Microsoft Teams webhook URL is the whole credential for that channel. Leave `url` out of `notifications.tfvars` for any of those, or for a URL with a token or key in its query string, and supply it from the `<account>-plan` environment's `TF_VAR_NOTIFICATION_WEBHOOK_SECRETS`, keyed like `notification_webhooks`. The same secret carries an optional `secret`, which Cloudflare sends in the `cf-webhook-auth` header so a generic receiver can reject a request that did not come from Cloudflare:

```bash
export TF_VAR_notification_webhook_secrets='{"prod_slack":{"url":"https://hooks.slack.com/services/..."},"prod_receiver":{"secret":"<random>"}}'
```

The plan fails for a credential-shaped URL in the file, a webhook with a URL in both places or in neither, and a secret keyed to no webhook. Both values land in this layer's state and saved plan in plain text. Cloudflare detects the destination type from the URL, so read `type` in the `notification_webhooks` output after the first apply (see [Reading a layer's outputs](#reading-a-layers-outputs)): a Slack URL reported as `generic` is being sent JSON the channel will not render. `last_success` and `last_failure` in the same output are Cloudflare's own record of whether anything arrived.

PagerDuty is connected in the dashboard (Notifications > Destinations) through PagerDuty's own OAuth flow, and has no Terraform resource. Take each service's ID from there and list it in `pagerduty_ids`.

### Adopting policies that already exist

Most accounts already have policies, created in the dashboard. Cloudflare allows two policies with the same name and alert type, so applying this layer against them does not fail: it creates a second copy, and every alert they cover arrives twice. To adopt them, map each key to its existing ID in `notification_policy_import_ids` and `notification_webhook_import_ids`, in that account's `notifications.tfvars`; `layers/notifications/imports.tf` imports them (both `<account_id>/<id>`) and carries the API queries. Read it before the first apply.

### Governing defaults

| Setting | Default | Effect |
|---|---|---|
| `default_policy_enabled` | `true` | A declared policy sends. Off is a per-policy statement, never a silent default. |
| `allowed_email_domains` | `[]` (any) | When set, fails the plan for a recipient outside the list. Alerts carry hostnames, origin addresses and attack detail. |
| `required_alert_types` | `[]` | Alert types every account must have an enabled policy for, such as `universal_ssl_event_type`. Empty because entitlement varies by plan. Checked in every folder the layer runs in, so a non-empty list also makes each environment's `notifications.tfvars` declare those policies. |
| `allow_insecure_webhook_urls` | `false` | Fails the plan for a plain `http://` webhook, checked against secret URLs as well, without printing them. |

### Out of Scope

- **PagerDuty connections**, made in the dashboard and referenced by ID.
- **Plan and product entitlement.** Whether an alert type is available to the account is decided by Cloudflare at apply.
- **Delivery.** Nothing here can tell whether a mailbox is read or a channel still exists; the `notification_webhooks` output is the nearest signal.
- **Zone-plan gating by alert type.** Unlike `logpush`, the layer does not check a zone's `zone_tier` against what an alert type needs, because Cloudflare does not publish that mapping by API name.

---

## Adding a new account

In enterprise and MSP environments, onboarding an account or tenant should follow isolated per-customer repository patterns rather than co-locating multiple clients in a single repository.

Managing multiple customers under one repository shares pipeline permissions, GitHub Environments, and R2 state access, exposing every tenant to a single operator mistake.

To provision a customer's repository, create it from this template - **Use this template** on [CloudflareLandingZone/cflz-management](https://github.com/CloudflareLandingZone/cflz-management), visibility **private** - in the customer's own GitHub organisation. Or let the [Cloudflare Landing Zone Release Manager](https://github.com/itsharryshelton/CloudflareLandingZone-Release-Manager) create and seed it; its README has the parameters.

Either way, the customer's repository:
1. Is private, in the customer's own organisation, with its own GitHub Environments and R2 state bucket.
2. Consumes the modules from the public Terraform Registry at pinned versions, so it carries no module code and needs no access to the module repositories.
3. Owns its account configuration tree (`deployment/accounts/**`) from then on. Template updates are taken deliberately, never pushed over operator edits.

### Onboarding Accounts within a Deployment Repository

Within your customer's dedicated deployment repository, you can manage more than one Cloudflare account. Environments of one account (`prod`, `dev`, `test`) are folders inside its tree, not separate accounts - see [Platform and environments](#platform-and-environments).

1. Create a directory `accounts/<account_name>/` with an `account.tfvars` holding the target Cloudflare Account ID.
2. Copy the platform files you need from `accounts/account_a/` into it: `account_governance.tfvars`, `device_posture.tfvars`, `devices.tfvars`, `gateway.tfvars`, `lists.tfvars`, `logpush.tfvars`, `notifications.tfvars`, `tags.tfvars`, `wan.tfvars`, `zerotrust.tfvars`. Leave out what the account does not use: a layer with no file does not run.
3. Create a folder per environment, `accounts/<account_name>/prod/` and so on, and copy the workload files you need from `accounts/account_a/prod/`: `zones.tfvars` first, then `zone_config.tfvars`, `dns.tfvars`, `waf.tfvars`, `rules.tfvars`, `certificates.tfvars`, `load_balancing.tfvars`, `origin_pulls.tfvars`, `pages.tfvars`, `r2.tfvars`, `workers.tfvars`, `d1.tfvars`, `tunnels.tfvars`, `turnstile.tfvars`, `ai_gateway.tfvars`, `bulk_redirects.tfvars`, `notifications.tfvars`, `tags.tfvars`.
4. Populate each environment's `zones.tfvars` with its zone inventory, and configure the layer-specific `.tfvars` files as required.
5. Create the plan environments by hand - `<account>-plan` and one `<account>-<env>-plan` per environment folder - then re-run `.github/scripts/bootstrap-environments.sh` for the `<account>-<layer>-apply` and `<account>-<env>-<layer>-apply` environments and `<account>-tags-apply`, and give each its own scoped `CLOUDFLARE_API_TOKEN` (`TOKEN_ENVIRONMENT=<env>` with `bootstrap-account-tokens.sh` makes an environment's set). With a state bucket per scope (`TF_BACKEND_BUCKET_PREFIX`), then run `ONLY_ACCOUNT=<account> bash .github/scripts/bootstrap-state-backend.sh` to create each scope's bucket and set its R2 keys in those environments; with one shared bucket the R2 credentials are repository secrets, shared by every account. See [VARIABLES_AND_SECRETS.md](../VARIABLES_AND_SECRETS.md).
6. The CI/CD pipeline dynamically discovers the new account tree and its environments and includes them in subsequent plan and apply runs.

No `.tf` orchestrator modifications are required.

### Adding an environment to an account

1. Create `accounts/<account>/<env>/` and add `zones.tfvars` plus a `<layer>.tfvars` for each layer the environment needs.
2. Create the `<account>-<env>-plan` environment by hand with a read-only token.
3. Run `ONLY_SCOPE=<env> REVIEWER_TEAMS="<team>" bash .github/scripts/bootstrap-environments.sh`. It creates one `<account>-<env>-<layer>-apply` environment per layer the folder uses, and the reviewers can differ from prod's.
4. Run `TOKEN_ENVIRONMENT=<env> bash .github/scripts/bootstrap-account-tokens.sh` and set each token in its environment.
5. With a state bucket per scope, run `ONLY_ACCOUNT=<account> ONLY_SCOPE=<env> bash .github/scripts/bootstrap-state-backend.sh`. It creates the environment's state bucket and sets its R2 keys in the environments from steps 2 and 3.
6. Run the Terraform Apply workflow with `environment=<env>`.

## Adding a new product layer

To introduce a new Cloudflare product layer:

1. Create a directory `layers/<product>/`, named after the Cloudflare product it manages.
2. Add the standard root files: `terraform.tf`, `providers.tf` (documenting the minimum required token permissions), `variables.tf`, `locals.tf`, `<subject>.tf`, and `outputs.tf`.
3. If the layer binds to zones, include `zone_lookup.tf` and define `referenced_zones` so it resolves zone keys dynamically via `data "cloudflare_zone"` instead of reading external state files.
4. Add `preflight.tf` to assert on all logical key references and platform guardrails at plan time.
5. Provide a baseline `defaults.auto.tfvars` where appropriate.
6. Add `<product>.tfvars` to each account folder or environment folder that should run it. If the layer manages something an account has exactly one of, add a `scope.tf` declaring `locals { deployment_scope = "platform" }`, so its tfvars cannot be placed in an environment folder, or `"single"` if it must run next to an environment's zones, so its tfvars can sit in only one folder per account.
7. Leave `.github/scripts/tf-matrix.sh` alone. A layer's tier is derived from its own source: a `data "cloudflare_zone"` block puts it in tier 3, anything else in tier 2. Only where that is wrong - the layer must apply ahead of everything, or must wait for zones without ever reading one - add a `tier.tf` to the layer declaring `locals { apply_tier = <1|2|3> }`, with a comment saying why the source cannot express it. The declaration wins over the derivation, and is range-checked and cross-checked against the `zone_base` call at selection time.
8. Add the layer to the `ci.yml` self-test: the per-layer loop, the `zones.tfvars` expectation if it declares `zones`, the tier 3 expectation if it resolves a zone, and the `tags.tfvars` expectation if it declares `resource_tags`.
9. Create a `<account>-<product>-apply` environment (`<account>-<env>-<product>-apply` in an environment folder) wherever the layer runs, each with its own scoped token (`ONLY_LAYER=<product>` with `bootstrap-environments.sh`). If the layer takes a `TF_VAR_` secret, add a conditional export to the plan step of `_terraform-run.yml`.
