output "stop_schedule_name" {
  description = "Nom de la planification d'arrêt"
  value       = aws_scheduler_schedule.stop.name
}
