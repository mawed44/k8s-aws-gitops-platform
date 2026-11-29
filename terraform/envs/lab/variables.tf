variable "region" {
  description = "Région AWS"
  type        = string
  default     = "eu-west-2"
}

variable "aws_profile" {
  description = "Profil AWS CLI"
  type        = string
  default     = "kube"
}

variable "project" {
  description = "Nom du projet"
  type        = string
  default     = "kube"
}

variable "environment" {
  description = "Nom de l'environnement"
  type        = string
  default     = "lab"
}

variable "availability_zone" {
  description = "Zone de disponibilité unique du lab (t4g.medium disponible en a/b/c/d)"
  type        = string
  default     = "eu-west-2a"
}

variable "alarm_email" {
  description = "E-mail des alertes (EFS...). À définir dans terraform.tfvars (non commité)"
  type        = string
  default     = ""
}

variable "nodes" {
  description = "Nœuds du cluster (identique à KubeQuest2 : kube-1 control plane + 2 workers)"
  type = map(object({
    role       = string
    private_ip = string
    public_eip = bool
  }))
  default = {
    "kube-1" = { role = "control-plane", private_ip = "10.0.1.11", public_eip = true }
    "kube-2" = { role = "worker", private_ip = "10.0.1.12", public_eip = false }
    "kube-3" = { role = "worker", private_ip = "10.0.1.13", public_eip = false }
  }
}

variable "instance_type" {
  description = <<-EOT
    Type d'instance des nœuds.
    KubeQuest2 utilise t4g.medium (ARM, 2 vCPU / 4 Go), non éligible au plan gratuit AWS.
    c7i-flex.large (x86, 2 vCPU / 4 Go) est éligible et offre la même mémoire.
    Si la mémoire manque : m7i-flex.large (2 vCPU / 8 Go, éligible aussi).
  EOT
  type        = string
  default     = "c7i-flex.large"
}
