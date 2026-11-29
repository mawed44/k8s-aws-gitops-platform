output "state_bucket" {
  description = "Nom du bucket S3 du state Terraform"
  value       = aws_s3_bucket.tfstate.bucket
}

output "backend_config" {
  description = "Bloc backend à utiliser dans terraform/envs/lab"
  value       = <<-EOT
    backend "s3" {
      bucket       = "${aws_s3_bucket.tfstate.bucket}"
      key          = "lab/terraform.tfstate"
      region       = "${var.region}"
      profile      = "${var.aws_profile}"
      encrypt      = true
      use_lockfile = true
    }
  EOT
}
