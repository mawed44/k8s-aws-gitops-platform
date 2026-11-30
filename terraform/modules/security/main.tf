# ---------------------------------------------------------------------------
# Module security
#  1. Security Group des nœuds Kubernetes (pare-feu)
#  2. Rôle IAM + instance profile (accès SSM, sans SSH ni clé)
#  3. Bucket S3 de transfert utilisé par Ansible (connexion aws_ssm)
# ---------------------------------------------------------------------------

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# ===========================================================================
# 1. Security Group des nœuds
# ===========================================================================
resource "aws_security_group" "nodes" {
  name        = "${var.name}-nodes-sg"
  description = "Noeuds Kubernetes : 80/443 publics, trafic interne libre, aucun SSH"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-nodes-sg" }
}

# Ports publics (80 = HTTP / challenge Let's Encrypt, 443 = HTTPS)
resource "aws_vpc_security_group_ingress_rule" "public" {
  for_each = {
    for pair in setproduct(var.public_ingress_ports, var.public_ingress_cidrs) :
    "${pair[0]}-${pair[1]}" => { port = pair[0], cidr = pair[1] }
  }

  security_group_id = aws_security_group.nodes.id
  description       = "Public TCP ${each.value.port}"
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
  cidr_ipv4         = each.value.cidr
}

# Tout le trafic entre les nœuds (API server, kubelet, etcd, CNI, NodePorts...)
resource "aws_vpc_security_group_ingress_rule" "intra_cluster" {
  security_group_id            = aws_security_group.nodes.id
  description                  = "Tout le trafic entre les noeuds du cluster"
  ip_protocol                  = "-1"
  referenced_security_group_id = aws_security_group.nodes.id
}

# Sortie libre (images, paquets, Let's Encrypt, endpoints SSM...)
resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.nodes.id
  description       = "Sortie vers Internet"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

# ===========================================================================
# 2. Rôle IAM des instances
# ===========================================================================
resource "aws_iam_role" "nodes" {
  name        = "${var.name}-nodes-role"
  description = "Role des noeuds Kubernetes (SSM + bucket de transfert Ansible)"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# Politique gérée par AWS : permet à l'agent SSM de l'instance de s'enregistrer
resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Accès limité au seul bucket de transfert Ansible (moindre privilège)
resource "aws_iam_role_policy" "ansible_transfer" {
  name = "ansible-ssm-transfer-bucket"
  role = aws_iam_role.nodes.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.ansible_transfer.arn}/*"
      },
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:GetBucketLocation"]
        Resource = aws_s3_bucket.ansible_transfer.arn
      }
    ]
  })
}

resource "aws_iam_instance_profile" "nodes" {
  name = "${var.name}-nodes-profile"
  role = aws_iam_role.nodes.name
}

# ===========================================================================
# 3. Bucket de transfert Ansible (fichiers temporaires, purgés après 1 jour)
# ===========================================================================
resource "aws_s3_bucket" "ansible_transfer" {
  bucket        = "${var.name}-ansible-ssm-${data.aws_caller_identity.current.account_id}-${data.aws_region.current.region}"
  force_destroy = true # contenu jetable
}

resource "aws_s3_bucket_server_side_encryption_configuration" "ansible_transfer" {
  bucket = aws_s3_bucket.ansible_transfer.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "ansible_transfer" {
  bucket                  = aws_s3_bucket.ansible_transfer.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "ansible_transfer" {
  bucket = aws_s3_bucket.ansible_transfer.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "ansible_transfer" {
  bucket = aws_s3_bucket.ansible_transfer.id

  rule {
    id     = "purge-temp-files"
    status = "Enabled"
    filter {}

    expiration {
      days = 1
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }
}

# ---------------------------------------------------------------------------
# 4. Préférences Session Manager (valables pour tout le compte, dans la région)
#    Par défaut, AWS coupe une session SSM après 20 min sans activité : le
#    tunnel vers l'API Kubernetes (scripts/k8s-tunnel.sh) tombait souvent.
#    On passe au maximum autorisé (60 min). Ces préférences sont stockées
#    dans le document "SSM-SessionManagerRunShell".
#    Si ce document existe déjà (préférences déjà ouvertes dans la console) :
#    terraform import module.security.aws_ssm_document.session_preferences SSM-SessionManagerRunShell
# ---------------------------------------------------------------------------
resource "aws_ssm_document" "session_preferences" {
  name            = "SSM-SessionManagerRunShell"
  document_type   = "Session"
  document_format = "JSON"

  content = jsonencode({
    schemaVersion = "1.0"
    description   = "Préférences Session Manager du projet ${var.name}"
    sessionType   = "Standard_Stream"
    inputs = {
      idleSessionTimeout          = tostring(var.ssm_idle_session_timeout)
      maxSessionDuration          = ""
      runAsEnabled                = false
      runAsDefaultUser            = ""
      s3BucketName                = ""
      s3KeyPrefix                 = ""
      s3EncryptionEnabled         = true
      cloudWatchLogGroupName      = ""
      cloudWatchEncryptionEnabled = true
      cloudWatchStreamingEnabled  = false
      kmsKeyId                    = ""
      shellProfile = {
        linux   = ""
        windows = ""
      }
    }
  })
}
