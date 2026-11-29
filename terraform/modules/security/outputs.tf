output "nodes_security_group_id" {
  description = "ID du Security Group des nœuds"
  value       = aws_security_group.nodes.id
}

output "instance_profile_name" {
  description = "Nom de l'instance profile à attacher aux EC2"
  value       = aws_iam_instance_profile.nodes.name
}

output "nodes_role_name" {
  description = "Nom du rôle IAM des nœuds"
  value       = aws_iam_role.nodes.name
}

output "ansible_transfer_bucket" {
  description = "Bucket S3 utilisé par la connexion Ansible aws_ssm"
  value       = aws_s3_bucket.ansible_transfer.bucket
}
