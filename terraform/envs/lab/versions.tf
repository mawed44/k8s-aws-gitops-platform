terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # State distant créé par ../../../bootstrap
  backend "s3" {
    bucket       = "kube-tfstate-195915447896-eu-west-2"
    key          = "lab/terraform.tfstate"
    region       = "eu-west-2"
    profile      = "kube"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region  = var.region
  profile = var.aws_profile

  # Tags appliqués automatiquement à toutes les ressources
  default_tags {
    tags = {
      Project     = var.project
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}
