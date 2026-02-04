# ============================================
# Magpie AI - Main Terraform Configuration
# ============================================

terraform {
  required_version = ">= 1.0"
  
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# ============================================
# Data Sources
# ============================================

# Get default VPC or create new one
data "aws_vpc" "default" {
  count   = var.create_new_vpc ? 0 : 1
  default = true
}

# Get available subnets in the VPC
data "aws_subnets" "available" {
  count = var.create_new_vpc ? 0 : 1
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default[0].id]
  }
}

# Latest Ubuntu 22.04 LTS AMI
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# ============================================
# VPC (Optional - only if default doesn't exist)
# ============================================

resource "aws_vpc" "main" {
  count                = var.create_new_vpc ? 1 : 0
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name    = "magpie-vpc"
    Project = var.project_tag
  }
}

resource "aws_subnet" "main" {
  count                   = var.create_new_vpc ? 1 : 0
  vpc_id                  = aws_vpc.main[0].id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true

  tags = {
    Name    = "magpie-subnet"
    Project = var.project_tag
  }
}

resource "aws_internet_gateway" "main" {
  count  = var.create_new_vpc ? 1 : 0
  vpc_id = aws_vpc.main[0].id

  tags = {
    Name    = "magpie-igw"
    Project = var.project_tag
  }
}

resource "aws_route_table" "main" {
  count  = var.create_new_vpc ? 1 : 0
  vpc_id = aws_vpc.main[0].id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main[0].id
  }

  tags = {
    Name    = "magpie-rt"
    Project = var.project_tag
  }
}

resource "aws_route_table_association" "main" {
  count          = var.create_new_vpc ? 1 : 0
  subnet_id      = aws_subnet.main[0].id
  route_table_id = aws_route_table.main[0].id
}

data "aws_availability_zones" "available" {
  state = "available"
}

# ============================================
# SSH Key Pair
# ============================================

resource "tls_private_key" "ssh" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "magpie" {
  key_name   = var.key_name
  public_key = tls_private_key.ssh.public_key_openssh

  tags = {
    Name    = var.key_name
    Project = var.project_tag
  }
}

resource "local_file" "private_key" {
  content         = tls_private_key.ssh.private_key_pem
  filename        = pathexpand("~/.ssh/${var.key_name}.pem")
  file_permission = "0400"
}

# ============================================
# Security Group
# ============================================

resource "aws_security_group" "magpie" {
  name        = "magpie-sg"
  description = "Security group for Magpie AI LLM platform"
  vpc_id      = var.create_new_vpc ? aws_vpc.main[0].id : data.aws_vpc.default[0].id

  # SSH
  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.ssh_allowed_cidr]
  }

  # HTTP
  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # HTTPS
  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # API (direct access during development)
  ingress {
    description = "API"
    from_port   = 8000
    to_port     = 8000
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Demo Backend
  ingress {
    description = "Demo Backend"
    from_port   = 8001
    to_port     = 8001
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Demo Frontend
  ingress {
    description = "Demo Frontend"
    from_port   = 3001
    to_port     = 3001
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Outbound - allow all
  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name    = "magpie-sg"
    Project = var.project_tag
  }
}

# ============================================
# User Data Script
# ============================================

locals {
  user_data = templatefile("${path.module}/user_data.sh", {
    git_repo       = var.git_repo
    git_branch     = var.git_branch
    admin_email    = var.admin_email
    openai_api_key = var.openai_api_key
  })
}

# ============================================
# Spot Instance Request
# ============================================

resource "aws_spot_instance_request" "magpie" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  spot_price             = var.spot_max_price
  spot_type              = "one-time"
  wait_for_fulfillment   = true
  key_name               = aws_key_pair.magpie.key_name
  vpc_security_group_ids = [aws_security_group.magpie.id]
  subnet_id              = var.create_new_vpc ? aws_subnet.main[0].id : data.aws_subnets.available[0].ids[0]

  user_data = local.user_data

  root_block_device {
    volume_size           = var.root_volume_size
    volume_type           = "gp3"
    delete_on_termination = true
  }

  tags = {
    Name    = "magpie-spot-request"
    Project = var.project_tag
  }

  # Tag the instance when created
  instance_interruption_behavior = "terminate"
}

# Tag the actual instance
resource "aws_ec2_tag" "instance_tags" {
  for_each = toset([
    "Name",
    "Project",
  ])

  resource_id = aws_spot_instance_request.magpie.spot_instance_id
  key         = each.key
  value       = each.key == "Name" ? "magpie-llm-server" : var.project_tag
}

# ============================================
# Wait for Instance to be Ready
# ============================================

resource "null_resource" "wait_for_instance" {
  depends_on = [aws_spot_instance_request.magpie]

  provisioner "local-exec" {
    command = "sleep 60"
  }
}
