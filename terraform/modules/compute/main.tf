# ---------------------------------------------------------------------------
# Module compute
# Les nœuds Kubernetes (EC2 Amazon Linux 2023, ARM64 ou x86_64 selon le type)
# + Elastic IP du point d'entrée.
# ---------------------------------------------------------------------------

# Caractéristiques du type d'instance choisi (architecture, burstable ou non)
data "aws_ec2_instance_type" "selected" {
  instance_type = var.instance_type
}

locals {
  # arm64 pour les Graviton (t4g...), x86_64 sinon (c7i-flex...)
  architecture = contains(data.aws_ec2_instance_type.selected.supported_architectures, "arm64") ? "arm64" : "x86_64"
  # Seules les instances "burstable" (t3, t4g...) acceptent un mode de crédits CPU
  is_burstable = data.aws_ec2_instance_type.selected.burstable_performance_supported
}

# Dernière AMI Amazon Linux 2023 de la bonne architecture, publiée par AWS dans SSM
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-${local.architecture}"
}

resource "aws_instance" "nodes" {
  for_each = var.nodes

  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = var.instance_type
  subnet_id              = var.subnet_id
  private_ip             = each.value.private_ip
  vpc_security_group_ids = var.security_group_ids
  iam_instance_profile   = var.instance_profile_name

  # IP publique volontaire : pas de NAT Gateway, c'est la voie de sortie vers Internet.
  # L'entrée reste filtrée par le Security Group (80/443 uniquement).
  associate_public_ip_address = true

  # Nécessaire si le CNI route directement les IP des pods (sans tunnel)
  source_dest_check = false

  dynamic "credit_specification" {
    for_each = local.is_burstable ? [1] : []
    content {
      cpu_credits = var.cpu_credits
    }
  }

  # IMDSv2 obligatoire ; hop limit 1 = les pods ne peuvent pas lire
  # les identifiants IAM du nœud via le service de métadonnées
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.root_volume_size_gb
    encrypted             = true
    delete_on_termination = true
    tags                  = { Name = "${each.key}-root" }
  }

  user_data = templatefile("${path.module}/user_data.sh.tftpl", {
    hostname        = each.key
    efs_dns_name    = var.efs_dns_name
    efs_mount_point = var.efs_mount_point
  })

  tags = {
    Name = each.key
    Role = each.value.role
  }

  lifecycle {
    # Une nouvelle AMI publiée par AWS ou une modif du script de boot
    # ne doivent PAS recréer un nœud du cluster.
    ignore_changes = [ami, user_data]
  }
}

# IP publique fixe (survit aux arrêts/redémarrages) pour le point d'entrée
resource "aws_eip" "entrypoint" {
  for_each = { for k, v in var.nodes : k => v if v.public_eip }

  domain   = "vpc"
  instance = aws_instance.nodes[each.key].id

  tags = { Name = "${each.key}-eip" }
}
