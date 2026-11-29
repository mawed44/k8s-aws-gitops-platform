output "vpc_id" {
  value = module.network.vpc_id
}

output "public_subnet_id" {
  value = module.network.public_subnet_id
}

output "nodes_security_group_id" {
  value = module.security.nodes_security_group_id
}

output "instance_profile_name" {
  value = module.security.instance_profile_name
}

output "ansible_transfer_bucket" {
  value = module.security.ansible_transfer_bucket
}

output "efs_id" {
  value = module.efs.file_system_id
}

output "efs_dns_name" {
  value = module.efs.dns_name
}

output "instance_ids" {
  value = module.compute.instance_ids
}

output "private_ips" {
  value = module.compute.private_ips
}

output "kube1_public_ip" {
  description = "IP publique fixe du point d'entrée"
  value       = module.compute.entrypoint_public_ips["kube-1"]
}

output "base_domain" {
  description = "Domaine sslip.io des services (ex: argocd.<base_domain>)"
  value       = "${replace(module.compute.entrypoint_public_ips["kube-1"], ".", "-")}.sslip.io"
}
