#!/bin/bash

# ============================================
# Magpie AI - EC2 Bootstrap Script
# ============================================
# Runs on EC2 instance to install dependencies
# and start Dockerized application with GPU support

set -euo pipefail

# Configuration (passed from create.sh)
GIT_REPO="${GIT_REPO:-https://github.com/shekharkalshetti/magpie-backend.git}"
GIT_BRANCH="${GIT_BRANCH:-main}"
APP_DIR="${HOME}/magpie-backend"

# Colors
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }

log_info "🚀 Starting Magpie AI Bootstrap"
log_info "================================"

# Update system
log_info "Updating system packages..."
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get upgrade -y -qq

# Install basic tools
log_info "Installing basic tools..."
sudo apt-get install -y -qq \
    curl \
    git \
    wget \
    vim \
    htop \
    ca-certificates \
    gnupg \
    lsb-release

# Install Docker
if ! command -v docker &> /dev/null; then
    log_info "Installing Docker..."
    curl -fsSL https://get.docker.com -o get-docker.sh
    sudo sh get-docker.sh
    sudo usermod -aG docker ubuntu
    rm get-docker.sh
    log_success "Docker installed"
else
    log_warning "Docker already installed"
fi

# Install Docker Compose plugin
if ! docker compose version &> /dev/null; then
    log_info "Installing Docker Compose plugin..."
    sudo apt-get install -y -qq docker-compose-plugin
    log_success "Docker Compose installed"
else
    log_warning "Docker Compose already installed"
fi

# Install NVIDIA drivers
if ! command -v nvidia-smi &> /dev/null; then
    log_info "Installing NVIDIA drivers (this may take 5-10 minutes)..."
    sudo apt-get install -y -qq linux-headers-$(uname -r)
    
    # Add NVIDIA package repository
    distribution=$(. /etc/os-release;echo $ID$VERSION_ID | sed -e 's/\.//g')
    wget https://developer.download.nvidia.com/compute/cuda/repos/$distribution/x86_64/cuda-keyring_1.0-1_all.deb
    sudo dpkg -i cuda-keyring_1.0-1_all.deb
    rm cuda-keyring_1.0-1_all.deb
    
    sudo apt-get update -qq
    sudo apt-get -y install cuda-drivers
    
    log_success "NVIDIA drivers installed"
else
    log_warning "NVIDIA drivers already installed"
fi

# Install NVIDIA Container Toolkit
if ! command -v nvidia-container-cli &> /dev/null; then
    log_info "Installing NVIDIA Container Toolkit..."
    
    distribution=$(. /etc/os-release;echo $ID$VERSION_ID)
    curl -s -L https://nvidia.github.io/libnvidia-container/gpgkey | sudo apt-key add -
    curl -s -L https://nvidia.github.io/libnvidia-container/$distribution/libnvidia-container.list | \
        sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list
    
    sudo apt-get update -qq
    sudo apt-get install -y -qq nvidia-container-toolkit
    sudo nvidia-ctk runtime configure --runtime=docker
    sudo systemctl restart docker
    
    log_success "NVIDIA Container Toolkit installed"
else
    log_warning "NVIDIA Container Toolkit already installed"
fi

# Verify GPU
log_info "Verifying GPU access..."
if nvidia-smi &> /dev/null; then
    log_success "GPU detected:"
    nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv,noheader
else
    log_warning "GPU not detected - may require reboot"
fi

# Clone repository
if [ -d "$APP_DIR" ]; then
    log_warning "Repository already exists, pulling latest..."
    cd "$APP_DIR"
    git pull origin "$GIT_BRANCH"
else
    log_info "Cloning repository..."
    git clone -b "$GIT_BRANCH" "$GIT_REPO" "$APP_DIR"
    cd "$APP_DIR"
fi

log_success "Repository ready at: $APP_DIR"

# Generate .env file
if [ ! -f .env ]; then
    log_info "Generating .env file..."
    cp .env.example .env
    
    # Generate secure random values
    SECRET_KEY=$(openssl rand -hex 32)
    JWT_SECRET=$(openssl rand -hex 32)
    POSTGRES_PASS=$(openssl rand -hex 16)
    ADMIN_PASS=$(openssl rand -base64 16)
    
    # Update .env
    sed -i "s/POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=$POSTGRES_PASS/" .env
    sed -i "s/SECRET_KEY=.*/SECRET_KEY=$SECRET_KEY/" .env
    sed -i "s/JWT_SECRET_KEY=.*/JWT_SECRET_KEY=$JWT_SECRET/" .env
    sed -i "s/ADMIN_PASSWORD=.*/ADMIN_PASSWORD=$ADMIN_PASS/" .env
    
    # Get public IP for CORS
    PUBLIC_IP=$(curl -s http://169.254.169.254/latest/meta-data/public-ipv4)
    sed -i "s|ALLOWED_ORIGINS=.*|ALLOWED_ORIGINS=[\"http://localhost:3000\",\"http://${PUBLIC_IP}:3000\",\"http://${PUBLIC_IP}\"]|" .env
    
    log_success ".env file created"
    
    # Save credentials for display
    cat > ~/magpie-credentials.txt << ENDCREDS
===========================================
Magpie AI - Admin Credentials
===========================================
Email: admin@magpie.local
Password: $ADMIN_PASS

Database Password: $POSTGRES_PASS

Access URLs:
API Docs: http://${PUBLIC_IP}/docs
Health Check: http://${PUBLIC_IP}/health

SSH Command:
ssh -i <your-key>.pem ubuntu@${PUBLIC_IP}

View Logs:
cd ~/magpie-backend && docker compose logs -f

===========================================
ENDCREDS
    
    log_success "Credentials saved to: ~/magpie-credentials.txt"
else
    log_warning ".env file already exists"
fi

# Pull Docker images
log_info "Pulling Docker images (this may take 10-15 minutes)..."
newgrp docker << ENDCOMMANDS
docker compose pull
ENDCOMMANDS

# Build custom images
log_info "Building application images..."
newgrp docker << ENDCOMMANDS
docker compose build
ENDCOMMANDS

# Start services
log_info "Starting services..."
newgrp docker << ENDCOMMANDS
docker compose up -d
ENDCOMMANDS

# Wait for services to be healthy
log_info "Waiting for services to be healthy..."
sleep 45

# Check service status
log_info "Service status:"
newgrp docker << ENDCOMMANDS
docker compose ps
ENDCOMMANDS

# Display final information
PUBLIC_IP=$(curl -s http://169.254.169.254/latest/meta-data/public-ipv4)

echo ""
log_success "🎉 Bootstrap Complete!"
echo ""
log_info "📍 Access Your Application:"
echo "   API Documentation: http://${PUBLIC_IP}/docs"
echo "   Health Check: http://${PUBLIC_IP}/health"
echo ""
log_info "🔑 Credentials:"
echo "   cat ~/magpie-credentials.txt"
echo ""
log_info "📊 View Logs:"
echo "   docker compose logs -f api"
echo "   docker compose logs -f llm"
echo "   docker compose logs -f worker"
echo ""
log_info "🔄 Restart Services:"
echo "   docker compose restart"
echo ""
log_info "🛑 Stop Services:"
echo "   docker compose down"
echo ""

exit 0
