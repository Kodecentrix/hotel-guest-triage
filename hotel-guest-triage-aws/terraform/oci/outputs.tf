output "monitor_public_ip" {
  description = "Put this in ansible/inventory.ini"
  value       = oci_core_instance.monitor.public_ip
}

output "grafana_url" {
  value = "http://${oci_core_instance.monitor.public_ip}:3000"
}

output "backup_bucket" {
  value = oci_objectstorage_bucket.backups.name
}

# A secret: anyone with this URL can WRITE into the bucket (but not read or delete).
# Read it once with: terraform output -raw backup_par_url
# then store it in AWS Secrets Manager (see README). Never paste it into chat or code.
output "backup_par_url" {
  value     = oci_objectstorage_preauthrequest.backup_writer.full_path
  sensitive = true
}

output "ocir_registry" {
  description = "GitHub variable OCIR_REGISTRY"
  value       = "ocir.${var.region}.oci.oraclecloud.com"
}

output "ocir_repository" {
  description = "GitHub variable OCIR_REPOSITORY (namespace/repository)"
  value       = "${data.oci_objectstorage_namespace.this.namespace}/${oci_artifacts_container_repository.app.display_name}"
}
