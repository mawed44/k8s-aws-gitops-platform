output "vpc_id" {
  description = "ID du VPC"
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "Plage d'adresses du VPC"
  value       = aws_vpc.this.cidr_block
}

output "public_subnet_id" {
  description = "ID du subnet public"
  value       = aws_subnet.public.id
}

output "availability_zone" {
  description = "Zone de disponibilité du subnet"
  value       = aws_subnet.public.availability_zone
}
