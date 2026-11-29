# ---------------------------------------------------------------------------
# Module efs
# Système de fichiers partagé monté sur /mnt/efs par les 3 nœuds.
# Sert de stockage persistant au cluster (base MySQL, Keycloak, sauvegardes).
# ---------------------------------------------------------------------------

resource "aws_efs_file_system" "this" {
  creation_token = "${var.name}-efs"
  encrypted      = true # chiffrement au repos (clé AWS gérée, gratuit)

  performance_mode = "generalPurpose"
  throughput_mode  = "bursting" # le moins cher pour un petit volume

  tags = { Name = "${var.name}-efs" }
}

# Pas de sauvegarde AWS Backup automatique (coût) :
# les sauvegardes applicatives seront faites par un CronJob Kubernetes.
resource "aws_efs_backup_policy" "this" {
  file_system_id = aws_efs_file_system.this.id
  backup_policy {
    status = "DISABLED"
  }
}

# --- Security Group de l'EFS : NFS (2049) uniquement depuis les nœuds ---
resource "aws_security_group" "efs" {
  name        = "${var.name}-efs-sg"
  description = "EFS : NFS uniquement depuis les noeuds du cluster"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-efs-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "nfs_from_nodes" {
  security_group_id            = aws_security_group.efs.id
  description                  = "NFS depuis les noeuds"
  ip_protocol                  = "tcp"
  from_port                    = 2049
  to_port                      = 2049
  referenced_security_group_id = var.client_security_group_id
}

# Point d'accès réseau de l'EFS dans le subnet des nœuds
resource "aws_efs_mount_target" "this" {
  file_system_id  = aws_efs_file_system.this.id
  subnet_id       = var.subnet_id
  security_groups = [aws_security_group.efs.id]
}

# ---------------------------------------------------------------------------
# Alerte d'occupation (équivalent de la limite 20 Go de KubeQuest2)
# ---------------------------------------------------------------------------
resource "aws_sns_topic" "efs_alarm" {
  count = var.alarm_email == "" ? 0 : 1
  name  = "${var.name}-efs-usage-alarm"
}

resource "aws_sns_topic_subscription" "efs_alarm_email" {
  count     = var.alarm_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.efs_alarm[0].arn
  protocol  = "email"
  endpoint  = var.alarm_email
}

resource "aws_cloudwatch_metric_alarm" "efs_usage" {
  alarm_name          = "${var.name}-efs-usage-above-${var.storage_alarm_threshold_gb}gb"
  alarm_description   = "Occupation de l'EFS supérieure à ${var.storage_alarm_threshold_gb} Go"
  namespace           = "AWS/EFS"
  metric_name         = "StorageBytes"
  statistic           = "Average"
  period              = 3600
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.storage_alarm_threshold_gb * 1024 * 1024 * 1024
  treat_missing_data  = "notBreaching"

  dimensions = {
    FileSystemId = aws_efs_file_system.this.id
    StorageClass = "Total"
  }

  alarm_actions = var.alarm_email == "" ? [] : [aws_sns_topic.efs_alarm[0].arn]
}
