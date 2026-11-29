variable "name" {
  description = "Préfixe des noms de ressources (ex: kube-lab)"
  type        = string
}

variable "vpc_id" {
  description = "ID du VPC où créer le Security Group"
  type        = string
}

variable "public_ingress_ports" {
  description = "Ports TCP ouverts depuis Internet (comme KubeQuest2 : HTTP et HTTPS uniquement)"
  type        = list(number)
  default     = [80, 443]
}

variable "public_ingress_cidrs" {
  description = "Plages autorisées à joindre les ports publics"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
