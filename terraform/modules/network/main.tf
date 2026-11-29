# ---------------------------------------------------------------------------
# Module network
# VPC + 1 subnet public + Internet Gateway.
# Pas de NAT Gateway : les nœuds sont dans un subnet public (comme KubeQuest2),
# ce qui évite ~35 $/mois. Les ports entrants restent filtrés par le Security Group.
# ---------------------------------------------------------------------------

resource "aws_vpc" "this" {
  cidr_block = var.vpc_cidr

  # Nécessaires pour résoudre le DNS de l'EFS et les noms internes des nœuds
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${var.name}-vpc" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-igw" }
}

resource "aws_subnet" "public" {
  vpc_id            = aws_vpc.this.id
  cidr_block        = var.public_subnet_cidr
  availability_zone = var.availability_zone

  # Les nœuds reçoivent une IP publique (dynamique) pour sortir vers Internet
  # (téléchargement des images, Let's Encrypt, SSM...). kube-1 aura en plus une EIP fixe.
  map_public_ip_on_launch = true

  tags = { Name = "${var.name}-public-${var.availability_zone}" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = { Name = "${var.name}-public-rt" }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# Bonne pratique : le Security Group "default" du VPC n'autorise plus rien.
# Toute ressource devra utiliser un SG explicite (module security).
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-default-sg-locked" }
}
