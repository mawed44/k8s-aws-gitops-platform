variable "name" {
  description = "Préfixe des noms de ressources (ex: kube-lab)"
  type        = string
}

variable "nodes" {
  description = <<-EOT
    Nœuds du cluster. La clé est le hostname (kube-1, kube-2...).
    - role       : "control-plane" ou "worker"
    - private_ip : IP privée fixe dans le subnet (stable pour kubeadm et Ansible)
    - public_eip : true = Elastic IP fixe (point d'entrée du cluster)
  EOT
  type = map(object({
    role       = string
    private_ip = string
    public_eip = bool
  }))
}

variable "instance_type" {
  description = "Type d'instance (KubeQuest2 : t4g.medium, ARM64 Graviton, 2 vCPU / 4 Go)"
  type        = string
  default     = "t4g.medium"
}

variable "cpu_credits" {
  description = "Mode des crédits CPU des t4g : unlimited (défaut AWS, pas de bridage) ou standard (bridé, jamais facturé en plus)"
  type        = string
  default     = "unlimited"
}

variable "root_volume_size_gb" {
  description = "Taille du disque système (images de conteneurs, logs...)"
  type        = number
  default     = 30
}

variable "subnet_id" {
  description = "Subnet des nœuds"
  type        = string
}

variable "security_group_ids" {
  description = "Security Groups attachés aux nœuds"
  type        = list(string)
}

variable "instance_profile_name" {
  description = "Instance profile IAM (accès SSM)"
  type        = string
}

variable "efs_dns_name" {
  description = "DNS de l'EFS monté sur /mnt/efs"
  type        = string
}

variable "efs_mount_point" {
  description = "Point de montage de l'EFS sur les nœuds"
  type        = string
  default     = "/mnt/efs"
}
