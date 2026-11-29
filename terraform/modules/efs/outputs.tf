output "file_system_id" {
  description = "ID de l'EFS (fs-xxxx)"
  value       = aws_efs_file_system.this.id
}

output "dns_name" {
  description = "Nom DNS de l'EFS, utilisé pour le montage NFS"
  value       = aws_efs_file_system.this.dns_name
}

output "mount_target_ip" {
  description = "IP privée du point de montage dans le subnet"
  value       = aws_efs_mount_target.this.ip_address
}
