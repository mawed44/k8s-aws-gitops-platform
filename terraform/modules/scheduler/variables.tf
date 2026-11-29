variable "name" {
  description = "Préfixe des noms de ressources (ex: kube-lab)"
  type        = string
}

variable "instance_ids" {
  description = "Instances à arrêter / démarrer automatiquement"
  type        = list(string)
}

variable "timezone" {
  description = "Fuseau horaire des planifications"
  type        = string
  default     = "Europe/Paris"
}

variable "stop_schedule" {
  description = "Expression cron d'arrêt (KubeQuest2 : tous les jours à 21h00, heure de Paris)"
  type        = string
  default     = "cron(0 21 * * ? *)"
}

variable "start_schedule" {
  description = "Expression cron de démarrage automatique (vide = pas de démarrage auto, comme KubeQuest2)"
  type        = string
  default     = ""
}
