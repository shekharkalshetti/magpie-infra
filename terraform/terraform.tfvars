# ============================================
# Magpie AI - Terraform Configuration
# ============================================
# Copy this file and customize as needed

# AWS Configuration
aws_region = "us-east-1"

# Instance Configuration
instance_type     = "g5.2xlarge"  # 1x A10G GPU, 8 vCPUs, 32GB RAM
root_volume_size  = 200           # GB
spot_max_price    = "0.60"        # USD/hour (50% of on-demand)

# Resource Tagging
project_tag = "magpie-llm-poc"

# SSH Configuration
key_name          = "magpie-ec2-key"
ssh_allowed_cidr  = "0.0.0.0/0"  # Restrict to your IP for better security

# Application Configuration
git_repo   = "https://github.com/shekharkalshetti/magpie-backend.git"
git_branch = "main"

# Admin Configuration
admin_email = "admin@magpie.local"

# VPC Configuration
# Set to true if default VPC doesn't exist in your region
create_new_vpc = false
