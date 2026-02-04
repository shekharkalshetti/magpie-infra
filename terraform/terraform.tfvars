# ============================================
# Magpie AI - Terraform Configuration
# ============================================
# Copy this file and customize as needed

# AWS Configuration
aws_region = "us-east-1"

# Instance Configuration
instance_type     = "g4dn.2xlarge"  # 1x T4 GPU (16GB), 8 vCPUs, 32GB RAM
root_volume_size  = 200              # GB
spot_max_price    = "0.35"           # USD/hour (~50% of on-demand $0.752)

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

# OpenAI API Key (optional - for demo chatbot)
# Get from: https://platform.openai.com/api-keys
openai_api_key = ""  # Leave empty to skip demo setup

# VPC Configuration
# Set to true if default VPC doesn't exist in your region
create_new_vpc = false
