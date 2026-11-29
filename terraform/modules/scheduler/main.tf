# ---------------------------------------------------------------------------
# Module scheduler
# Arrêt automatique des nœuds chaque soir (équivalent du "shutdown script"
# de KubeQuest2), via EventBridge Scheduler qui appelle directement l'API EC2.
# ---------------------------------------------------------------------------

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

locals {
  instance_arns = [
    for id in var.instance_ids :
    "arn:aws:ec2:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:instance/${id}"
  ]
}

# Rôle assumé par EventBridge Scheduler, limité aux seules instances du cluster
resource "aws_iam_role" "scheduler" {
  name = "${var.name}-scheduler-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "scheduler.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id }
      }
    }]
  })
}

resource "aws_iam_role_policy" "scheduler" {
  name = "start-stop-cluster-instances"
  role = aws_iam_role.scheduler.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["ec2:StopInstances", "ec2:StartInstances"]
      Resource = local.instance_arns
    }]
  })
}

# Arrêt tous les soirs
resource "aws_scheduler_schedule" "stop" {
  name                         = "${var.name}-stop-nodes"
  description                  = "Arret automatique des noeuds du cluster"
  schedule_expression          = var.stop_schedule
  schedule_expression_timezone = var.timezone

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ec2:stopInstances"
    role_arn = aws_iam_role.scheduler.arn
    input    = jsonencode({ InstanceIds = var.instance_ids })
  }
}

# Démarrage automatique (optionnel)
resource "aws_scheduler_schedule" "start" {
  count = var.start_schedule == "" ? 0 : 1

  name                         = "${var.name}-start-nodes"
  description                  = "Demarrage automatique des noeuds du cluster"
  schedule_expression          = var.start_schedule
  schedule_expression_timezone = var.timezone

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ec2:startInstances"
    role_arn = aws_iam_role.scheduler.arn
    input    = jsonencode({ InstanceIds = var.instance_ids })
  }
}
