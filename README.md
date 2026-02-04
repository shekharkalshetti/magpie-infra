# Magpie AI - AWS Infrastructure Scripts

Automated setup for deploying Magpie AI LLM monitoring platform on AWS EC2 Spot instances with GPU support.

## 🎯 What This Does

- Creates AWS infrastructure (EC2 Spot, Security Group, Key Pair)
- Launches g4dn.2xlarge instance with NVIDIA T4 GPU (16GB)
- Installs Docker, NVIDIA drivers, and dependencies
- Deploys Dockerized application stack (FastAPI + PostgreSQL + Redis + vLLM)
- **Automatically creates admin user, demo project, and API keys**
- Deploys demo frontend and backend with pre-configured credentials
- Provides clean teardown of all resources

## 🔑 API Key Management

The deployment **automatically generates** a demo project and API key during bootstrap.
No manual configuration needed! See [API_KEY_MANAGEMENT.md](./API_KEY_MANAGEMENT.md) for details.

## 💰 Cost

- **Running**: ~$0.25-0.35/hour (g4dn.2xlarge Spot instance, 50-55% savings vs on-demand)
- **On-Demand Price**: $0.752/hour
- **Stopped**: $0.00/hour (all resources deleted after teardown)
- **Storage**: ~$20/month (200GB gp3)

## 📋 Prerequisites

1. **AWS CLI** installed and configured

   ```bash
   aws --version  # Should show v2.x.x
   aws configure  # Enter your AWS credentials
   ```

2. **AWS Permissions** - Your IAM user/role needs:
   - EC2 (full access)
   - VPC (read access)
   - Spot instance requests

3. **Region with G5 instances** - Edit `config.env` to use:
   - `us-east-1` (N. Virginia) ✅
   - `us-west-2` (Oregon) ✅
   - `eu-west-1` (Ireland) ✅
   - Other regions: Check G5 availability

## 🚀 Quick Start

### 1. Configure

Edit `config.env`:

```bash
AWS_REGION="us-east-1"          # Change to your preferred region
SSH_ALLOWED_CIDR="0.0.0.0/0"    # Restrict to your IP for security
```

### 2. Deploy

```bash
chmod +x create.sh
./create.sh
```

This will:

- ⏱️ Take 15-20 minutes total
- 🔑 Create SSH key at `~/.ssh/magpie-ec2-key.pem`
- 🖥️ Launch GPU-enabled EC2 instance
- 📦 Install all dependencies
- 🐳 Start Docker containers
- 📝 Display access URLs

### 3. Access

After deployment completes:

```bash
# API Documentation
http://<PUBLIC-IP>/docs

# Health Check
http://<PUBLIC-IP>/health

# SSH Access
ssh -i ~/.ssh/magpie-ec2-key.pem ubuntu@<PUBLIC-IP>

# View Logs
ssh -i ~/.ssh/magpie-ec2-key.pem ubuntu@<PUBLIC-IP> \
  'cd ~/magpie-backend && docker compose logs -f'
```

### 4. Get Credentials

```bash
ssh -i ~/.ssh/magpie-ec2-key.pem ubuntu@<PUBLIC-IP>
cat ~/magpie-credentials.txt
```

### 5. Teardown

```bash
chmod +x destroy.sh
./destroy.sh
```

**This will:**

- ✅ Terminate EC2 instance
- ✅ Delete security group
- ✅ Delete SSH key pair
- ✅ Cancel spot requests
- ✅ Delete orphaned EBS volumes
- ✅ Verify cleanup

**After teardown, your AWS cost is $0.00/hour**

## 📁 Files

```
infra/
├── config.env       # Configuration (edit this first)
├── create.sh        # Creates AWS resources & deploys app
├── bootstrap.sh     # Runs on EC2 to install dependencies
├── destroy.sh       # Tears down all resources
└── README.md        # This file
```

## 🔧 Configuration Options

### Instance Type (config.env)

```bash
INSTANCE_TYPE="g5.2xlarge"   # 1x A10G, 8 vCPU, 32GB RAM (~$0.60/hr)
# or
INSTANCE_TYPE="g5.xlarge"    # 1x A10G, 4 vCPU, 16GB RAM (~$0.40/hr)
```

### Spot Price

```bash
SPOT_MAX_PRICE="0.60"  # Default: 50% of on-demand
# Adjust based on region and availability
```

### Security

```bash
# Lock down SSH to your IP only
SSH_ALLOWED_CIDR="1.2.3.4/32"

# Or allow from anywhere (less secure)
SSH_ALLOWED_CIDR="0.0.0.0/0"
```

## 🐛 Troubleshooting

### Spot Instance Not Launching

```bash
# Check current spot prices
aws ec2 describe-spot-price-history \
  --region us-east-1 \
  --instance-types g5.2xlarge \
  --product-descriptions "Linux/UNIX" \
  --max-results 5

# Increase your max price in config.env
SPOT_MAX_PRICE="0.80"
```

### GPU Not Detected

```bash
# SSH into instance
ssh -i ~/.ssh/magpie-ec2-key.pem ubuntu@<PUBLIC-IP>

# Check GPU
nvidia-smi

# If not found, reboot
sudo reboot

# Wait 2 minutes, reconnect, check again
```

### Docker Containers Not Starting

```bash
# SSH into instance
ssh -i ~/.ssh/magpie-ec2-key.pem ubuntu@<PUBLIC-IP>

# Check logs
cd ~/magpie-backend
docker compose logs

# Restart specific service
docker compose restart api
docker compose restart llm
```

### Can't Connect to API

```bash
# Check if nginx is running
docker compose ps

# Check security group
aws ec2 describe-security-groups \
  --region us-east-1 \
  --filters "Name=group-name,Values=magpie-sg"

# Test from instance itself
ssh -i ~/.ssh/magpie-ec2-key.pem ubuntu@<PUBLIC-IP>
curl http://localhost/health
```

## 🔒 Security Best Practices

1. **Restrict SSH Access**

   ```bash
   # In config.env, use your IP
   SSH_ALLOWED_CIDR="$(curl -s ifconfig.me)/32"
   ```

2. **Use AWS Secrets Manager** (for production)
   - Don't hardcode credentials in .env
   - Use AWS Secrets Manager or Parameter Store

3. **Enable HTTPS** (for production)
   - Get a domain name
   - Use Let's Encrypt with nginx
   - Uncomment HTTPS block in nginx.conf

4. **Regular Updates**
   ```bash
   # SSH into instance
   sudo apt-get update && sudo apt-get upgrade -y
   docker compose pull
   docker compose up -d
   ```

## 📊 Monitoring

### Check Costs

```bash
# AWS CLI
aws ce get-cost-and-usage \
  --time-period Start=2026-01-01,End=2026-01-31 \
  --granularity MONTHLY \
  --metrics "UnblendedCost" \
  --group-by Type=SERVICE

# Or use AWS Cost Explorer in console
```

### Resource Utilization

```bash
# SSH into instance
ssh -i ~/.ssh/magpie-ec2-key.pem ubuntu@<PUBLIC-IP>

# CPU/RAM
htop

# GPU
nvidia-smi

# Docker stats
docker stats
```

## 🔄 Updates & Maintenance

### Update Application Code

```bash
# SSH into instance
ssh -i ~/.ssh/magpie-ec2-key.pem ubuntu@<PUBLIC-IP>

cd ~/magpie-backend
git pull origin main
docker compose build
docker compose up -d
```

### Backup Data

```bash
# Backup PostgreSQL
docker compose exec postgres pg_dump -U magpie magpie > backup.sql

# Copy to local machine
scp -i ~/.ssh/magpie-ec2-key.pem \
  ubuntu@<PUBLIC-IP>:~/magpie-backend/backup.sql \
  ./
```

## ❓ FAQ

**Q: What happens if my Spot instance is terminated?**
A: All data is lost. This setup is for temporary/demo usage. For production, use on-demand instances or add data persistence.

**Q: Can I stop the instance instead of terminating?**
A: Yes, but you'll still pay for EBS storage. Better to destroy and recreate when needed.

**Q: How do I change the GPU model?**
A: Change `MODEL_NAME` in docker-compose.yml and rebuild the LLM container.

**Q: Can I deploy multiple instances?**
A: Yes, but change `PROJECT_TAG` in config.env for each deployment to avoid conflicts.

**Q: Is this production-ready?**
A: No, this is for POC/demo/testing. For production:

- Use on-demand instances
- Add data backups
- Enable HTTPS
- Use managed databases (RDS)
- Add monitoring/alerting
- Implement CI/CD

## 📝 License

This infrastructure code is part of the Magpie AI project.

## 🤝 Support

Issues? Check:

1. AWS Console → EC2 → Spot Requests
2. Instance logs: `/var/log/cloud-init-output.log`
3. Docker logs: `docker compose logs`

---

**Remember**: Run `./destroy.sh` when done to avoid charges! 💸
