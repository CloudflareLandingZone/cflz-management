#The token is read from CLOUDFLARE_API_TOKEN
#
# Minimum token scope for this layer: Account Workers R2 Storage:Edit, which
# covers the bucket itself and every configuration object hanging off it - CORS,
# lifecycle, object lock and the r2.dev public URL.
#
# Custom domains need two more, and only if var.r2_buckets declares any:
#   Zone:Read     so data.cloudflare_zone can resolve a domain to its ID
#   Zone DNS:Edit because attaching a custom domain writes the record that points
#                 the hostname at the bucket
#
# The token does NOT need Zone:Edit, and grants nothing over object data: object
# reads and writes use a separate S3 access key this layer neither creates nor holds.
provider "cloudflare" {}
