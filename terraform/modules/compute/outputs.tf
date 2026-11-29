output "instance_ids" {
  description = "ID des instances, par nom de nœud"
  value       = { for k, v in aws_instance.nodes : k => v.id }
}

output "private_ips" {
  description = "IP privées (stables), par nom de nœud"
  value       = { for k, v in aws_instance.nodes : k => v.private_ip }
}

output "architecture" {
  description = "Architecture CPU des nœuds (arm64 ou x86_64)"
  value       = local.architecture
}

output "entrypoint_public_ips" {
  description = "IP publiques fixes (Elastic IP), par nom de nœud"
  value       = { for k, v in aws_eip.entrypoint : k => v.public_ip }
}
