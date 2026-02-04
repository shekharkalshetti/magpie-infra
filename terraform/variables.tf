# ============================================
# Magpie AI - Terraform Variables
# ============================================

variable "aws_region" {
  description = "AWS region for deployment"
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = "EC2 instance type (G4/G5 family for GPU)"
  type        = string
  default     = "g4dn.2xlarge"
}

variable "root_volume_size" {
  description = "Root volume size in GB"
  type        = number
  default     = 200
}

variable "spot_max_price" {
  description = "Maximum price for spot instance (USD/hour)"
  type        = string
  default     = "0.60"
}

variable "project_tag" {
  description = "Project tag for resource identification"
  type        = string
  default     = "magpie-llm-poc"
}

variable "ssh_allowed_cidr" {
  description = "CIDR block allowed for SSH access"
  type        = string
  default     = "0.0.0.0/0"
}

variable "git_repo" {
  description = "Git repository URL for application code"
  type        = string
  default     = "https://github.com/shekharkalshetti/magpie-backend.git"
}

variable "git_branch" {
  description = "Git branch to deploy"
  type        = string
  default     = "main"
}

variable "key_name" {
  description = "Name for SSH key pair"
  type        = string
  default     = "magpie-ec2-key"
}

variable "admin_email" {
  description = "Admin user email"
  type        = string
  default     = "admin@magpie.local"
}

variable "openai_api_key" {
  description = "OpenAI API key for demo (optional)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "create_new_vpc" {
  description = "Create a new VPC instead of using default"
  type        = bool
  default     = false
}
