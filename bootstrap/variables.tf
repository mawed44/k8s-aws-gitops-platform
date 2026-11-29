variable "region" {
  description = "Région AWS du projet"
  type        = string
  default     = "eu-west-2"
}

variable "aws_profile" {
  description = "Profil AWS CLI à utiliser (créé avec `aws login --profile kube`)"
  type        = string
  default     = "kube"
}

variable "project" {
  description = "Nom court du projet, utilisé pour les noms et tags"
  type        = string
  default     = "kube"
}
