variable "name" {
  description = "Préfixe des noms de ressources (ex: kube-lab)"
  type        = string
}

variable "vpc_cidr" {
  description = "Plage d'adresses du VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  description = "Plage d'adresses du subnet public qui héberge les nœuds"
  type        = string
  default     = "10.0.1.0/24"
}

variable "availability_zone" {
  description = "Zone de disponibilité du subnet (ex: eu-west-2a)"
  type        = string
}
