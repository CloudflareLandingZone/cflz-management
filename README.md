# Cloudflare Landing Zones (CFLZ)

Enterprise-grade Infrastructure-as-Code (IaC) for managing Cloudflare footprints through a single set of standardised modules.

New here? The [Wiki](https://github.com/CloudflareLandingZone/cflz-management/wiki) has the task guides for operators who change configuration. Engineers changing the Terraform itself should start with [deployment/README.md](deployment/README.md) and [CONTRIBUTING.md](CONTRIBUTING.md).

Newest Version of the Archived Repo: https://github.com/itsharryshelton/CloudflareLandingZone

### TLDR: How to setup:
1. Click "Use this template" at the top right; copy into your Organization (Team or Enterprise, Free won't work with Environments needed)
2. (Recommended) Make a copy of each Module in your Org, set your cflz-management to reference those. If the copies are private, create the GitHub App in [Deployment step 3](#3-github-app-for-private-module-copies) so the pipeline can read them,
3. (Alternative) Use the existing open source modules as the reference - no change, but no control over the modules.
4. Follow the VARIABLES_AND_SECRETS.md and Wiki to get all the correct requirements in - I recommend you use the Release Manager Tool below, as it helps speed it up; or point your AI Agent at this and ask it to help you.

This is the management repository template: layers, account configuration and pipelines live here. Do not share your management repo between customers or accounts; each ideally in their own dedicated Org with no access between the two. 

The modules live in their own repositories in the [CloudflareLandingZone organisation](https://github.com/orgs/CloudflareLandingZone/repositories) and are published on the [Terraform Registry](https://registry.terraform.io/namespaces/CloudflareLandingZone). 

To start your own copy, use [Release Manager](https://github.com/itsharryshelton/CloudflareLandingZone-Release-Manager)

## Why a landing zone

A Landing Zone is the agreed baseline an environment uses before any workload arrives. Identity, network topologies, security posture, naming conventions, and guardrails are decided once and enforced universally. Without one, every environment becomes an ad-hoc build, creating configuration drift and audit blind spots.

Azure Landing Zones (ALZ) established this standard for cloud adoption. CFLZ applies the exact same enterprise architectural rigour to Cloudflare.

### The Core Principles

- GitOps Over "Click-Ops"
- Declarative State & Drift Detection
- Separation of Logic & Configuration

--------------------------------

### Platform Landing Zone (Account Governance)

The Platform Landing Zone establishes the Cloudflare edge foundation. It defines how you structure your Cloudflare Account(s), enforcing global security governance, and deliver shared edge capabilities centrally. 

A Platform Landing Zone consists of account-level governance configurations and centralised infrastructure services. A core function of the platform layer is providing a standardised, automated mechanism to vend zone-level Application Landing Zones to development and workload teams.

### Application Landing Zone (Zone & Workload Level)

Each web application, microservice, or domain operates inside a dedicated Application Landing Zone. It encapsulates all Cloudflare resources owned and operated by specific workload teams across development, staging, and production environments.

- Manages zone DNS records, custom WAF rules, cache and origin rules, Cloudflare Workers/Pages, R2 buckets, and Load Balancers.
- Each zone selects its posture by name from platform catalogues - WAF baseline rules and rate limits, zone settings over platform defaults - allowing teams domain autonomy while inheriting global platform guardrails.

### Repository Structure

CFLZ abstracts infrastructure logic away from customer data, allowing onboarding or DNS modifications to occur strictly as configuration edits.

```text
├── deployment/
│   ├── layers/                # Fleet-shaped orchestrators calling baseline modules
│   └── accounts/              # Customer & account configuration (.tfvars live here)
│       └── <account>/         #   platform: account-level config, one state per layer
│           ├── prod/          #   workloads: zones, WAF, DNS, Workers... own state, own approvals
│           ├── dev/
│           └── test/
```

- Modules: agnostic, reusable building blocks that know nothing about specific accounts or API keys. Each lives in its own `terraform-cloudflare-lz-<module>` repository and is consumed from the Terraform Registry.
- deployment/layers/: Top-level orchestration layers that compose modules into complete environments.
- deployment/accounts/: The only directory operators edit. Contains .tfvars per Cloudflare account: platform config in the account folder, and application workloads in one folder per environment (`prod`, `dev`, `test`, or any other name). Each environment has its own state, tokens and approvals, so a dev change never plans prod.

## Decoupled Layer Architecture

Monolithic Terraform states create blast radius vulnerabilities within enterprise edge environments. CFLZ resolves this by decomposing infrastructure into discrete, decoupled layers.

```text
Platform Layer (Central Governance)
├── account_governance   (Account members, user groups and their RBAC policies)
├── zerotrust            (Zero Trust organisation, IdPs, Access groups, policies and applications, service tokens)
├── device_posture       (Device posture checks, MDM and EDR integrations such as Intune and CrowdStrike)
├── devices              (Cloudflare One Client settings, device profiles, split tunnels, Local Domain Fallback)
├── tunnels              (Cloudflare Tunnels, Mesh nodes, public hostnames, private network routes)
├── gateway              (SWG egress filtering: DNS, network, and HTTP, with Zero Trust lists, DLP profiles and DNS locations)
├── lists                (Account-wide IP, ASN and hostname lists that WAF rules reference)
├── bulk_redirects       (Account-wide URL redirect lists and the rules that apply them)
├── logpush              (Log streams: audit, Gateway and zone logs to a SIEM or R2 - Enterprise)
├── notifications        (Alert policies - certificates, DDoS, origin errors, incidents - and their webhook destinations)
├── turnstile            (Turnstile widgets: the CAPTCHA replacement embedded in a form)
├── ai_gateway           (AI Gateway: LLM traffic proxy - logging, caching, rate and spend limits, DLP, guardrails, dynamic routes)
└── wan                  (Magic WAN IPsec and GRE tunnels, BGP, static routes)

Application Layer (Zone & Workload Scope)
├── d1                   (D1 databases and their schema migrations, bound by key from workers)
├── zones                (Zone lifecycle, rate plans, TLS posture and settings, bot management)
│   ├── dns              (DNS records)
│   ├── waf              (Firewall rules, rate limiting, managed rulesets, bot traffic rules)
│   ├── rules            (Cache, request header transform, origin, redirect and configuration rules)
│   ├── load_balancing   (Health monitors, origin pools, failover logic)
│   ├── origin_pulls     (Authenticated Origin Pulls: edge-to-origin mTLS, zone-wide and per hostname)
│   ├── certificates     (Edge certificates - Advanced Certificate Manager packs, Total TLS, custom uploads - and Origin CA)
│   ├── workers          (Workers, KV, queues, D1 bindings, routes, custom domains, cron triggers)
│   ├── pages            (Pages projects: Jamstack front ends, branch deploys, bindings, custom domains)
│   └── r2               (Buckets, CORS, lifecycle and retention rules, custom domains)
```

### Architectural Principles

- **Independent State Segmentation:** An apply failure, configuration drift, or state corruption within a high-velocity layer (such as `waf` or `r2`) can never compromise foundational DNS zones or account-level routing. Zone deletion - the most destructive failure mode in Cloudflare - is architecturally isolated to the `zones` layer alone.
- **Least-Privilege Scoped Credentials:** Each pipeline runner operates under an API token restricted strictly to its layer domain. The `waf` runner holds `Zone WAF:Edit` and `Zone:Read`, preventing it from altering DNS or modifying account RBAC. Only `account_governance` is granted identity management privileges, ensuring complete separation between edge traffic rules and administrative access.
- **Dynamic Plan-Time Discovery:** Layers do not consume `terraform_remote_state` outputs. Instead, workload layers resolve parent zone metadata dynamically via native data source filters at plan time. This eliminates rigid pipeline locking, enabling concurrent execution and independent layer migrations without inter-state coupling.
- **Targeted Blast Containment:** Security controls, routing configurations, and identity policies can be reviewed, tested, and promoted independently, aligning Cloudflare operations with enterprise Zero Trust and Microsoft Cloud Adoption Framework (CAF) governance principles.


## Deployment

Environments should follow two core architectural patterns:

### 1. Isolated Per-Customer Repositories

Do not run multiple customers inside a single repository directory. Managing multiple clients under one repo shares pipeline permissions and state keys, exposing all clients to a single operator error.

> [!TIP]
> **Best Practice:** Copy or fork this repository into the customer’s own isolated estate (their GitHub Organisation, their R2 state bucket, their scoped API tokens) using the [Release Manager](https://github.com/itsharryshelton/CloudflareLandingZone-Release-Manager).

### 2. Versioned Modules

Layers reference released, versioned modules. Every module is published on the [Terraform Registry](https://registry.terraform.io/namespaces/CloudflareLandingZone) or make your own private copy for complete control (Recommended), and every layer pins an exact version:

```hcl
module "dns" {
  source  = "CloudflareLandingZone/lz-dns-records/cloudflare"
  version = "1.2.0"
}
```

Or, from a module repository you publish privately yourself:

```hcl
module "dns" {
  source = "git::https://github.com/your-org/terraform-cloudflare-lz-dns-records.git?ref=v1.2.0"
}
```

This guarantees that changes on `main` do not automatically alter live infrastructure until a customer explicitly bumps their module version in their deployment layer. Pin an exact version rather than a range: Terraform's lock file records providers, not modules, so a range would take a new module release on the next `terraform init`. This repository uses the Registry form. To use your own private copies of the modules instead, point each `source` at your copy of its `terraform-cloudflare-lz-<module>` repository, then complete step 3 below.

### 3. GitHub App for Private Module Copies

***Skip this step if your layers source the public Registry modules.***

A workflow's `GITHUB_TOKEN` can read the management repository only. If the modules are private copies in your organisation, `terraform init` cannot clone them and fails with `could not read Username for 'https://github.com'`. A read-only GitHub App gives the pipeline access:

1. In your organisation, create a GitHub App with a single permission, **Repository permissions: Contents -> Read-only**, and the webhook switched off.
2. Generate a private key for the App. Save the PEM, header and footer lines included, as the repository secret `MODULES_APP_PRIVATE_KEY`, and the numeric App ID as the repository variable `MODULES_APP_ID`.
3. Install the App on the private module repositories only ("Only select repositories"), not on the whole organisation.
4. Set the `repository` input's default in [`.github/actions/modules-auth/action.yml`](.github/actions/modules-auth/action.yml) to those repository names, comma-separated and without the owner. While it is empty the action skips itself and the App is never used.

Each job that runs `terraform init` then mints a short-lived token scoped to those repositories. Full detail is in [Reading the private modules repository](.github/workflows/README.md#reading-the-private-modules-repository).

## CFLZ vs Cloudflare Guidance

Cloudflare's official Terraform best practices recommend organising configurations strictly by **Account > Zone > Product** (e.g., `account_a/zone_a/dns/`) and explicitly advise operators to *"Avoid modules (or use them sparingly)"*. While adequate for simple setups with a handful of domains, that layout collapses under enterprise and MSP operational demands. CFLZ deliberately takes an alternative architectural route.

### 1. Resolving Cloudflare's "Avoid Modules" Dilemma

Cloudflare’s official documentation warns against modules primarily because teams often create monolithic, polymorphic abstractions that hide critical security and network behaviours behind complex operators and unpinned paths. When a shared monolithic module changes internally, dependent resources can be unexpectedly altered or recreated.

CFLZ's production model-using dedicated repositories with isolated scopes and immutable SemVer tags-directly resolves this:

- **Interface Stability:** Breaking changes to a module (such as modifying required inputs or altering resource addressing that triggers recreation) cannot reach target customer environments without an explicit, intentional tag bump in the layer's `.tf` file.
- **Independent Lifecycle:** An update to `terraform-cloudflare-lz-waf` does not alter the checksum or state lifecycle of `terraform-cloudflare-lz-dns`.
- **Auditability:** Dedicated repositories allow fine-grained commit histories and vulnerability tracking per Cloudflare product area, aligning directly with enterprise change management and ISO/SOC2 audit standards.

> [!IMPORTANT]
> **Enforce GitHub Tag Protection & Commit-Pinned Sources:** In a production implementation (as opposed to this upstream template repository), each module should reside in its own dedicated repository. Operators must configure **GitHub Tag Protection Rules** on module repositories to guarantee that release tags cannot be overwritten or deleted. For maximum immutability, layers should reference tagged releases or commit SHAs.

### 2. Orchestration vs Zone Directory Duplication

Cloudflare's recommended structure treats each zone as a filesystem directory containing duplicate `.tf` files. For an enterprise or MSP managing 50+ zones across multiple accounts, this leads to hundreds of redundant files: bumping a provider version or adjusting a baseline setting requires edits across dozens of directories.

CFLZ inverts this:
- **Product Layers as Root Orchestrators:** Code lives once under `deployment/layers/<product>/`.
- **Zones as Data Declarations:** Zones are managed as entries (`for_each` maps) inside `deployment/accounts/<account>/<env>/zones.tfvars`.
- **Targeted Operations Without Monoliths:** Unlike monolithic workspaces, layers can be targeted individually in CI/CD pipelines (`tf-matrix.sh`), ensuring fast execution, discrete plans, and an isolated blast radius per product.



## CI/CD Pipeline & State Management

CFLZ uses GitHub Actions. Terraform is executed exclusively inside the pipeline - never on local developer workstations.

| Workflow                                                       | Trigger                          | Touches Cloudflare? | Can change anything?              |
| ----------------------------------------------------------------| ----------------------------------| ---------------------| -----------------------------------|
| [`ci.yml`](.github/workflows/ci.yml)                           | Every PR, every push to `main`, manual | No            | A git tag only: offline validation & linting, then a release tag on a green push to `main` (`#major` / `#minor` in a commit message since the last tag, else patch) |
| [`secret-scanning.yml`](.github/workflows/secret-scanning.yml) | Every PR, push to `main`, manual | No                  | No                                |
| [`terraform-plan.yml`](.github/workflows/terraform-plan.yml)   | Manual dispatch only             | Reads               | No                                |
| [`terraform-apply.yml`](.github/workflows/terraform-apply.yml) | Manual dispatch only             | Reads & writes      | Yes, after human approval         |
| [`state-forget.yml`](.github/workflows/state-forget.yml)       | Manual dispatch only             | No                  | State only, after approval        |
| [`state-unlock.yml`](.github/workflows/state-unlock.yml)       | Manual dispatch only             | No                  | State lock only, after approval   |
| [`_terraform-run.yml`](.github/workflows/_terraform-run.yml)   | Reusable (called by plan/apply)  | Per caller mode     | Controlled by caller              |

### Operational Governance & Safety Guardrails

- **Apply Never Runs Without an Approved Plan:** `terraform-apply.yml` has no automated `push` trigger. It plans first, publishes the plan artifact, halts for designated human reviewer approval within the target GitHub Environment, and then applies that exact, immutable plan file. There is no `-auto-approve` flag and no destroy path anywhere in the platform.
- **Automated Secret Scanning (`secret-scanning.yml`):** Runs on every pull request, push to `main`, and manual dispatch.
- **Zero-Downtime State Refactoring (`state-forget.yml`):** A maintenance workflow that instructs Terraform to forget a resource without deleting it at Cloudflare (`terraform state rm`).
- **State Lock Recovery (`state-unlock.yml`):** Safely releases abandoned lockfiles in Cloudflare R2 left behind by cancelled or interrupted pipeline jobs.
- **R2 State Backend with Native Locking:** Terraform state resides in Cloudflare R2 (By default design).
- **Proactive API Rate Limiting:** The provider's requests are paced through a loopback HTTP rate limiter ([`cf-api-throttle.py`](.github/scripts/cf-api-throttle.py)). This prevents plan and apply runs breaching Cloudflare's threshold of 1,200 requests per 5 minutes per credential.
- **Resource Tagging:** Zones, Access applications, R2 buckets, KV namespaces, D1 databases, queues and Workers are tagged from the `tags.tfvars` of the account folder or environment folder that owns them. Every managed resource carries `managed-by` and `layer`, so anything created by hand stands out. See [Resource tags](.github/workflows/README.md#resource-tags).
- **Least-Privilege Environment Scoping:** Each account folder, and each environment folder inside it, has one plan GitHub Environment holding a read-only token (`<account>-plan`, `<account>-<env>-plan`) and one apply environment per layer holding that layer's write token (`<account>-<layer>-apply`, `<account>-<env>-<layer>-apply`) behind a required reviewer, so a credential for one layer cannot change another. A separate `<account>-tags-apply` environment holds a tag-only token for the resource tags job. The R2 state keys are repository secrets scoped to the state bucket alone. See [VARIABLES_AND_SECRETS.md](VARIABLES_AND_SECRETS.md).



## Documentation

| Document                                                   | For                                                                              |
| ------------------------------------------------------------| ----------------------------------------------------------------------------------|
| [Wiki](https://github.com/CloudflareLandingZone/cflz-management/wiki) | Task guides for operators: adding a zone, a record, a WAF rule, a bucket |
| [VARIABLES_AND_SECRETS.md](VARIABLES_AND_SECRETS.md)       | Quick reference: every GitHub variable, secret and environment to set, per layer |
| [deployment/README.md](deployment/README.md)               | How layers and accounts fit together, and each layer's inputs and guardrails    |
| [.github/workflows/README.md](.github/workflows/README.md) | Pipeline, environments, token scopes, security notes                             |
| [CONTRIBUTING.md](CONTRIBUTING.md)                         | Changing the Terraform rather than the configuration                             |
| [Module repositories](https://github.com/orgs/CloudflareLandingZone/repositories) | One repository per module, each with a generated README of its inputs and outputs |
| [deployment/layers/d1/migrations/README.md](deployment/layers/d1/migrations/README.md) | D1 schema migrations: naming, and how the pipeline applies them |
| [deployment/layers/workers/data/kv/README.md](deployment/layers/workers/data/kv/README.md) | KV data: what Terraform owns, and bulk datasets loaded after apply |
| [deployment/layers/origin_pulls/ca/README.md](deployment/layers/origin_pulls/ca/README.md) | The vendored Cloudflare Origin Pull CA, and refreshing it |

> ## A Note on Feature Coverage & Maintenance
> This project is designed to give you a solid, enterprise-ready starting point for deploying Cloudflare Landing Zones, but it doesn't cover every single Cloudflare feature out of the box. You may find that your specific deployment requires tweaking the `.tf` files to add new variables or support additional resources.  
> 
> While core capabilities are tested, I can't test every edge case or keep up with every provider update instantly. If you hit a gap, find a bug, or want to add a feature, please check out [`CONTRIBUTING.md`](CONTRIBUTING.md) and submit a Pull Request!
> At a minimum, before I commit I've formatted & validated terraform formatting and run offline tests against the guardrails; and tested the deployment where I'm able to. I do not have a timeline for features, I add when I have the time or think needs adding next; any requests please submit.

## Licence

Distributed under the Apache License 2.0 - See [LICENSE](LICENSE) and [NOTICE](NOTICE).

### Open-Source & BSL Considerations
- Apache-2.0 License: You are free to copy, modify, and run this code for commercial clients privately without triggering file-level copyleft obligations (unlike MPL-2.0).
- Terraform BSL / OpenTofu: Terraform (v1.6+) is licensed under the Business Source License (BSL 1.1) by IBM. CFLZ relies on standard HCL features, but is developed and tested only against Terraform (the pipeline pins 1.14.6). OpenTofu (MPL-2.0) is untested. Before relying on it, check that your OpenTofu version satisfies `required_version = ">= 1.12.0"`, which OpenTofu compares with its own version number, and that it short-circuits `||` and `&&`, which the guardrails rely on.
