locals {
  name = "${var.project}-${var.environment}" # ex: kube-lab
}

# --- Réseau : VPC, subnet public, Internet Gateway ---
module "network" {
  source = "../../modules/network"

  name              = local.name
  availability_zone = var.availability_zone
}

# --- Sécurité : Security Group, rôle IAM SSM, bucket de transfert Ansible ---
module "security" {
  source = "../../modules/security"

  name   = local.name
  vpc_id = module.network.vpc_id
}

# --- Stockage partagé : EFS monté sur /mnt/efs par les nœuds ---
module "efs" {
  source = "../../modules/efs"

  name                     = local.name
  vpc_id                   = module.network.vpc_id
  subnet_id                = module.network.public_subnet_id
  client_security_group_id = module.security.nodes_security_group_id
  alarm_email              = var.alarm_email
}

# --- Calcul : les 3 nœuds Kubernetes + Elastic IP de kube-1 ---
module "compute" {
  source = "../../modules/compute"

  name                  = local.name
  nodes                 = var.nodes
  instance_type         = var.instance_type
  subnet_id             = module.network.public_subnet_id
  security_group_ids    = [module.security.nodes_security_group_id]
  instance_profile_name = module.security.instance_profile_name
  efs_dns_name          = module.efs.dns_name

  # L'EFS doit être joignable avant le premier démarrage des nœuds
  depends_on = [module.efs]
}

# --- Arrêt automatique des nœuds à 21h (heure de Paris) ---
module "scheduler" {
  source = "../../modules/scheduler"

  name         = local.name
  instance_ids = values(module.compute.instance_ids)
}
