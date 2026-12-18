terraform {
  required_version = ">= 1.12.0"

  required_providers {
    cloudflare = {
      source = "cloudflare/cloudflare"
      # Not the ~> 5.7 most layers carry: 5.27.0 fixed the Mesh node `ha` read,
      # without which an HA node is replaced on every apply. The module sets the
      # same floor; stating it here too keeps the lock file's recorded
      # constraint honest.
      version = "~> 5.27"
    }
  }

  # ---------------------------------------------------------------------------
  # Remote state: Cloudflare R2 via the S3-compatible backend
  # ---------------------------------------------------------------------------
  # https://developers.cloudflare.com/terraform/advanced-topics/remote-backend/
  #
  # One state per account per layer:
  #
  #   terraform init -reconfigure \
  #     -backend-config="bucket=<state-bucket>" \
  #     -backend-config="key=<account_key>/tunnels.tfstate" \
  #     -backend-config="endpoints={s3=\"https://<state-account-id>.r2.cloudflarestorage.com\"}"
  #
  # Credentials come from the environment, NEVER from this file:
  #   AWS_ACCESS_KEY_ID     = R2 access key id
  #   AWS_SECRET_ACCESS_KEY = R2 secret access key
  # Use a bucket-scoped R2 API token with Object Read & Write only.
  #
  # LOCKING: R2 has no DynamoDB equivalent, so two concurrent applies against one
  # state key can corrupt it. `use_lockfile = true` locks using S3 conditional
  # writes, which R2 supports, and needs Terraform 1.11 or newer. The pipeline
  # also serialises per state key. See ../zones/terraform.tf for the full
  # reasoning, including why required_version is 1.12.
  #
  # THIS LAYER'S STATE HOLDS NO CONNECTOR CREDENTIAL. No tunnel secret is sent, so
  # Cloudflare generates one it never returns, and the connector token is never
  # read. What state does hold is a map of the internal estate: every published
  # hostname, the internal service URL behind it, and every private range and
  # the tunnel that reaches it. Keep it as private as any other layer's.
  #
  # Left commented so CI can run `terraform init -backend=false` with no R2
  # dependency. Uncomment for any real deployment.
  #
  # backend "s3" {
  #   region                      = "auto"
  #   use_path_style              = true
  #   use_lockfile                = true
  #   skip_credentials_validation = true
  #   skip_metadata_api_check     = true
  #   skip_region_validation      = true
  #   skip_requesting_account_id  = true
  #   skip_s3_checksum            = true
  # }
}
