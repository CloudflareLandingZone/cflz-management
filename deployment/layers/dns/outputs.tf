output "dns_record_ids" {
  description = "Zone key => (record key => Cloudflare record ID)."
  value       = { for key, dns in module.dns : key => dns.record_ids }
}

output "record_counts" {
  description = "Zone key => number of Terraform-managed records."
  value       = { for key, dns in module.dns : key => dns.record_count }
}

output "zone_ids" {
  description = "Zone key => resolved zone ID, for the zones this layer manages records in."
  value       = { for key, zone in data.cloudflare_zone.this : key => zone.zone_id }
}
