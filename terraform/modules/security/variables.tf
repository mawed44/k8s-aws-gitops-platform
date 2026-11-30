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

variable "ssm_idle_session_timeout" {
  description = "Minutes d'inactivité avant fermeture d'une session SSM (1 à 60, défaut AWS : 20)"
  type        = number
  default     = 60

  validation {
    condition     = var.ssm_idle_session_timeout >= 1 && var.ssm_idle_session_timeout <= 60
    error_message = "AWS accepte de 1 à 60 minutes."
  }
}
