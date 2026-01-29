# Magpie AI - Terraform Infrastructure

Automated AWS deployment for Magpie AI LLM monitoring platform using Terraform.

## Prerequisites

1. **AWS CLI** configured with credentials

   ```bash
   aws configure
   ```

2. **Terraform** installed (v1.0+)

   ```bash
   brew install terraform  # macOS
   # or download from https://www.terraform.io/downloads
   ```

3. **Verify setup**
   ```bash
   aws sts get-caller-identity  # Should return your AWS account
   terraform version            # Should show v1.0+
   ```

## Quick Start

```bash
cd infra/terraform

# 1. Initialize Terraform
terraform init

# 2. Preview changes
terraform plan

# 3. Deploy
terraform apply

# 4. Get outputs (IP, URLs, credentials)
terraform output

# 5. Teardown (when done)
terraform destroy
```

## Configuration

Edit `terraform.tfvars` to customize:

```hcl
# Region and instance
aws_region      = "us-east-1"
instance_type   = "g5.2xlarge"
spot_max_price  = "0.60"

# SSH access
ssh_allowed_cidr = "0.0.0.0/0"  # Change to your IP for security

# Application
git_repo   = "https://github.com/yourusername/magpie-backend.git"
git_branch = "main"
```

## What Gets Created

- **VPC** (if default doesn't exist)
  - Subnet, Internet Gateway, Route Table
- **EC2 Spot Instance** (G5.2xlarge)
  - NVIDIA A10G GPU
  - 200GB gp3 storage
  - Ubuntu 22.04 LTS
- **Security Group**
  - Ports: 22 (SSH), 80 (HTTP), 443 (HTTPS), 8000 (API)
- **SSH Key Pair**
  - Saved to `~/.ssh/magpie-ec2-key.pem`
- **Docker Environment**
  - PostgreSQL, Redis, API, Worker, Nginx, vLLM

## Deployment Timeline

```
terraform apply
├─ Resources creation: ~2 min
├─ Instance startup: ~1 min
├─ Docker installation: ~2 min
├─ NVIDIA setup: ~3 min
├─ Image build: ~5 min
└─ Service startup: ~2 min
Total: ~15 minutes
```

## Accessing the Deployment

After `terraform apply` completes:

```bash
# View all outputs
terraform output

# View deployment summary
terraform output deployment_summary

# SSH into instance
terraform output ssh_command | bash

# Get admin credentials
terraform output credentials_command | bash

# Check health
curl $(terraform output -raw health_url)
```

## Common Commands

```bash
# View current state
terraform show

# View specific output
terraform output public_ip

# Update infrastructure (change instance type, etc.)
terraform apply

# View logs
ssh -i ~/.ssh/magpie-ec2-key.pem ubuntu@$(terraform output -raw public_ip) \
  'cd ~/magpie-backend && docker compose logs -f'

# Restart a service
ssh -i ~/.ssh/magpie-ec2-key.pem ubuntu@$(terraform output -raw public_ip) \
  'cd ~/magpie-backend && docker compose restart api'
```

## Troubleshooting

### 1. Spot Instance Not Fulfilled

```bash
# Check spot request status
aws ec2 describe-spot-instance-requests --region us-east-1

# Increase max price or switch to on-demand:
# In main.tf, comment out spot_instance_request and uncomment aws_instance
```

### 2. VPC Not Found

```bash
# Set create_new_vpc = true in terraform.tfvars
# Or create default VPC manually:
aws ec2 create-default-vpc --region us-east-1
```

### 3. Bootstrap Failed

```bash
# SSH into instance and check logs
ssh -i ~/.ssh/magpie-ec2-key.pem ubuntu@$(terraform output -raw public_ip)
tail -f /var/log/magpie-bootstrap.log
```

### 4. Services Not Starting

```bash
# Check Docker status
ssh -i ~/.ssh/magpie-ec2-key.pem ubuntu@$(terraform output -raw public_ip)
cd ~/magpie-backend
docker compose ps
docker compose logs
```

## Cost Optimization

**Spot Instance:**

- Cost: ~$0.40-0.60/hour
- Savings: ~50% vs on-demand ($1.21/hour)
- Risk: Can be interrupted (rare for g5.2xlarge)

**Always destroy when not in use:**

```bash
terraform destroy  # Takes ~3 minutes
```

**State is preserved locally, easy to recreate:**

```bash
terraform apply  # Same configuration, new instance
```

## Security Best Practices

1. **Restrict SSH access**

   ```hcl
   ssh_allowed_cidr = "YOUR_IP/32"  # In terraform.tfvars
   ```

2. **Use separate AWS account** for testing/POC

3. **Enable CloudTrail** for audit logs

4. **Rotate credentials regularly**
   ```bash
   terraform destroy && terraform apply  # New passwords
   ```

## Advanced Usage

### Use Different Region

```hcl
# terraform.tfvars
aws_region = "us-west-2"
```

### Change Instance Type

```hcl
# terraform.tfvars
instance_type = "g5.xlarge"  # Smaller/cheaper
# or
instance_type = "g5.4xlarge"  # Larger/more GPU
```

### Use On-Demand Instead of Spot

```hcl
# In main.tf, replace aws_spot_instance_request with:
resource "aws_instance" "magpie" {
  ami           = data.aws_ami.ubuntu.id
  instance_type = var.instance_type
  # ... rest same as spot config
}
```

### Custom User Data

Edit `user_data.sh` to customize bootstrap process.

## Migration from Bash Scripts

**Old way:**

```bash
./create.sh   # 370 lines of bash
./destroy.sh  # 250 lines of cleanup
```

**New way:**

```bash
terraform apply    # Declarative, idempotent
terraform destroy  # Complete cleanup guaranteed
```

**Benefits:**

- ✅ State management (knows what's deployed)
- ✅ Idempotent (safe to run multiple times)
- ✅ Plan before apply (preview changes)
- ✅ Automatic dependency resolution
- ✅ Easy to version control
- ✅ Better error handling

## Files Structure

```
terraform/
├── main.tf           # Main infrastructure
├── variables.tf      # Input variables
├── outputs.tf        # Output values
├── terraform.tfvars  # Your configuration
├── user_data.sh      # Bootstrap script
├── .gitignore        # Ignore state files
└── README.md         # This file
```

## Support

- Terraform Docs: https://registry.terraform.io/providers/hashicorp/aws/latest/docs
- AWS EC2 G5: https://aws.amazon.com/ec2/instance-types/g5/
- Issues: Check bootstrap logs at `/var/log/magpie-bootstrap.log`
