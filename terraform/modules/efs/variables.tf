variable "name" {
  description = "Préfixe des noms de ressources (ex: kube-lab)"
  type        = string
}

variable "vpc_id" {
  description = "ID du VPC"
  type        = string
}

variable "subnet_id" {
  description = "Subnet où créer le point de montage (mount target)"
  type        = string
}

variable "client_security_group_id" {
  description = "Security Group des clients autorisés à monter l'EFS (les nœuds)"
  type        = string
}

variable "storage_alarm_threshold_gb" {
  description = "Seuil d'alerte d'occupation (Go). KubeQuest2 impose une limite de 20 Go."
  type        = number
  default     = 18
}

variable "alarm_email" {
  description = "E-mail qui reçoit l'alerte d'occupation (vide = pas de notification)"
  type        = string
  default     = ""
}
