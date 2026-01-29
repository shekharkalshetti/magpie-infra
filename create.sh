#!/bin/bash

# ============================================
# Magpie AI - AWS Infrastructure Creation
# ============================================
# Creates AWS resources and launches EC2 Spot instance
# with GPU support for LLM inference

set -euo pipefail

# Load configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.env"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# Check prerequisites
check_prerequisites() {
    log_info "Checking prerequisites..."
    
    if ! command -v aws &> /dev/null; then
        log_error "AWS CLI not found. Install: https://aws.amazon.com/cli/"
        exit 1
    fi
    
    if ! aws sts get-caller-identity &> /dev/null; then
        log_error "AWS CLI not configured. Run: aws configure"
        exit 1
    fi
    
    log_success "Prerequisites check passed"
}

# Find latest Ubuntu 22.04 AMI
find_ubuntu_ami() {
    if [ -n "$AMI_ID" ]; then
        log_info "Using specified AMI: $AMI_ID"
        return
    fi
    
    log_info "Finding latest Ubuntu 22.04 LTS AMI in ${AWS_REGION}..."
    
    AMI_ID=$(aws ec2 describe-images \
        --region "$AWS_REGION" \
        --owners 099720109477 \
        --filters \
            "Name=name,Values=ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*" \
            "Name=state,Values=available" \
        --query 'Images | sort_by(@, &CreationDate) | [-1].ImageId' \
        --output text)
    
    if [ -z "$AMI_ID" ] || [ "$AMI_ID" == "None" ]; then
        log_error "Failed to find Ubuntu 22.04 AMI"
        exit 1
    fi
    
    log_success "Found AMI: $AMI_ID"
}

# Create SSH key pair
create_key_pair() {
    log_info "Checking SSH key pair..."
    
    if aws ec2 describe-key-pairs --region "$AWS_REGION" --key-names "$KEY_NAME" &> /dev/null; then
        log_warning "Key pair $KEY_NAME already exists, skipping creation"
        
        if [ ! -f "$KEY_PATH" ]; then
            log_error "Key pair exists in AWS but local file $KEY_PATH not found"
            log_error "Either delete the AWS key pair or provide the local key file"
            exit 1
        fi
    else
        log_info "Creating SSH key pair: $KEY_NAME"
        
        aws ec2 create-key-pair \
            --region "$AWS_REGION" \
            --key-name "$KEY_NAME" \
            --query 'KeyMaterial' \
            --output text > "$KEY_PATH"
        
        chmod 400 "$KEY_PATH"
        log_success "Key pair created: $KEY_PATH"
    fi
}

# Create security group
create_security_group() {
    log_info "Checking security group..."
    
    # Check if security group exists
    SG_ID=$(aws ec2 describe-security-groups \
        --region "$AWS_REGION" \
        --filters "Name=group-name,Values=$SG_NAME" \
        --query 'SecurityGroups[0].GroupId' \
        --output text 2>/dev/null || echo "")
    
    if [ -n "$SG_ID" ] && [ "$SG_ID" != "None" ]; then
        log_warning "Security group $SG_NAME already exists: $SG_ID"
        return
    fi
    
    log_info "Creating security group: $SG_NAME"
    
    # Get default VPC
    VPC_ID=$(aws ec2 describe-vpcs \
        --region "$AWS_REGION" \
        --filters "Name=isDefault,Values=true" \
        --query 'Vpcs[0].VpcId' \
        --output text)
    
    if [ -z "$VPC_ID" ] || [ "$VPC_ID" == "None" ]; then
        log_error "No default VPC found"
        exit 1
    fi
    
    # Create security group
    SG_ID=$(aws ec2 create-security-group \
        --region "$AWS_REGION" \
        --group-name "$SG_NAME" \
        --description "$SG_DESCRIPTION" \
        --vpc-id "$VPC_ID" \
        --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$SG_NAME},{Key=Project,Value=$PROJECT_TAG}]" \
        --query 'GroupId' \
        --output text)
    
    log_info "Security group created: $SG_ID"
    
    # Add ingress rules
    log_info "Configuring security group rules..."
    
    # SSH
    aws ec2 authorize-security-group-ingress \
        --region "$AWS_REGION" \
        --group-id "$SG_ID" \
        --protocol tcp \
        --port 22 \
        --cidr "$SSH_ALLOWED_CIDR" \
        --tag-specifications "ResourceType=security-group-rule,Tags=[{Key=Name,Value=SSH},{Key=Project,Value=$PROJECT_TAG}]" \
        > /dev/null
    
    # HTTP
    aws ec2 authorize-security-group-ingress \
        --region "$AWS_REGION" \
        --group-id "$SG_ID" \
        --protocol tcp \
        --port 80 \
        --cidr "0.0.0.0/0" \
        --tag-specifications "ResourceType=security-group-rule,Tags=[{Key=Name,Value=HTTP},{Key=Project,Value=$PROJECT_TAG}]" \
        > /dev/null
    
    # HTTPS
    aws ec2 authorize-security-group-ingress \
        --region "$AWS_REGION" \
        --group-id "$SG_ID" \
        --protocol tcp \
        --port 443 \
        --cidr "0.0.0.0/0" \
        --tag-specifications "ResourceType=security-group-rule,Tags=[{Key=Name,Value=HTTPS},{Key=Project,Value=$PROJECT_TAG}]" \
        > /dev/null
    
    # API (for direct access during development)
    aws ec2 authorize-security-group-ingress \
        --region "$AWS_REGION" \
        --group-id "$SG_ID" \
        --protocol tcp \
        --port 8000 \
        --cidr "0.0.0.0/0" \
        --tag-specifications "ResourceType=security-group-rule,Tags=[{Key=Name,Value=API},{Key=Project,Value=$PROJECT_TAG}]" \
        > /dev/null
    
    log_success "Security group configured: $SG_ID"
}

# Launch Spot EC2 instance
launch_spot_instance() {
    log_info "Launching EC2 Spot instance..."
    
    # Create user data script
    USER_DATA=$(base64 -w 0 << 'EOF'
#!/bin/bash
set -e
echo "Starting instance bootstrap..."
# Bootstrap will be run via SSH after instance is ready
EOF
)
    
    # Launch spot instance
    log_info "Requesting Spot instance: $INSTANCE_TYPE in $AWS_REGION"
    log_info "Max price: \$$SPOT_MAX_PRICE/hour"
    
    SPOT_REQUEST=$(aws ec2 request-spot-instances \
        --region "$AWS_REGION" \
        --spot-price "$SPOT_MAX_PRICE" \
        --instance-count 1 \
        --type "one-time" \
        --launch-specification "{
            \"ImageId\": \"$AMI_ID\",
            \"InstanceType\": \"$INSTANCE_TYPE\",
            \"KeyName\": \"$KEY_NAME\",
            \"SecurityGroupIds\": [\"$SG_ID\"],
            \"BlockDeviceMappings\": [{
                \"DeviceName\": \"/dev/sda1\",
                \"Ebs\": {
                    \"VolumeSize\": $ROOT_VOLUME_SIZE,
                    \"VolumeType\": \"gp3\",
                    \"DeleteOnTermination\": true
                }
            }],
            \"UserData\": \"$USER_DATA\"
        }" \
        --query 'SpotInstanceRequests[0].SpotInstanceRequestId' \
        --output text)
    
    log_info "Spot request created: $SPOT_REQUEST"
    log_info "Waiting for instance to launch..."
    
    # Wait for spot request to be fulfilled
    for i in {1..60}; do
        INSTANCE_ID=$(aws ec2 describe-spot-instance-requests \
            --region "$AWS_REGION" \
            --spot-instance-request-ids "$SPOT_REQUEST" \
            --query 'SpotInstanceRequests[0].InstanceId' \
            --output text 2>/dev/null || echo "")
        
        if [ -n "$INSTANCE_ID" ] && [ "$INSTANCE_ID" != "None" ]; then
            break
        fi
        
        if [ $i -eq 60 ]; then
            log_error "Timeout waiting for spot instance"
            exit 1
        fi
        
        echo -n "."
        sleep 5
    done
    
    echo ""
    log_success "Instance launched: $INSTANCE_ID"
    
    # Tag the instance
    log_info "Tagging instance..."
    aws ec2 create-tags \
        --region "$AWS_REGION" \
        --resources "$INSTANCE_ID" \
        --tags \
            "Key=Name,Value=magpie-llm-server" \
            "Key=Project,Value=$PROJECT_TAG"
    
    # Wait for instance to be running
    log_info "Waiting for instance to be running..."
    aws ec2 wait instance-running \
        --region "$AWS_REGION" \
        --instance-ids "$INSTANCE_ID"
    
    # Get public IP
    PUBLIC_IP=$(aws ec2 describe-instances \
        --region "$AWS_REGION" \
        --instance-ids "$INSTANCE_ID" \
        --query 'Reservations[0].Instances[0].PublicIpAddress' \
        --output text)
    
    log_success "Instance running at: $PUBLIC_IP"
    
    # Save instance details
    cat > "${SCRIPT_DIR}/.instance_info" << ENDINFO
INSTANCE_ID=$INSTANCE_ID
PUBLIC_IP=$PUBLIC_IP
SG_ID=$SG_ID
KEY_NAME=$KEY_NAME
SPOT_REQUEST=$SPOT_REQUEST
ENDINFO
    
    log_info "Waiting ${INSTANCE_READY_WAIT}s for instance initialization..."
    sleep "$INSTANCE_READY_WAIT"
}

# Bootstrap the instance
bootstrap_instance() {
    log_info "Bootstrapping instance..."
    
    source "${SCRIPT_DIR}/.instance_info"
    
    # Copy bootstrap script
    log_info "Copying bootstrap script to instance..."
    scp -i "$KEY_PATH" \
        -o StrictHostKeyChecking=no \
        -o UserKnownHostsFile=/dev/null \
        -o LogLevel=ERROR \
        "${SCRIPT_DIR}/bootstrap.sh" \
        "ubuntu@${PUBLIC_IP}:~/"
    
    # Execute bootstrap
    log_info "Executing bootstrap on instance..."
    ssh -i "$KEY_PATH" \
        -o StrictHostKeyChecking=no \
        -o UserKnownHostsFile=/dev/null \
        -o LogLevel=ERROR \
        "ubuntu@${PUBLIC_IP}" \
        "chmod +x ~/bootstrap.sh && GIT_REPO='${GIT_REPO}' GIT_BRANCH='${GIT_BRANCH}' ~/bootstrap.sh"
    
    log_success "Bootstrap completed!"
}

# Main execution
main() {
    echo ""
    log_info "🚀 Magpie AI - AWS Infrastructure Setup"
    log_info "=========================================="
    echo ""
    
    check_prerequisites
    find_ubuntu_ami
    create_key_pair
    create_security_group
    launch_spot_instance
    bootstrap_instance
    
    source "${SCRIPT_DIR}/.instance_info"
    
    echo ""
    log_success "🎉 Deployment Complete!"
    echo ""
    log_info "📍 Instance Details:"
    echo "   Instance ID: $INSTANCE_ID"
    echo "   Public IP: $PUBLIC_IP"
    echo "   SSH Key: $KEY_PATH"
    echo ""
    log_info "🔗 Access Points:"
    echo "   API Docs: http://${PUBLIC_IP}/docs"
    echo "   Health: http://${PUBLIC_IP}/health"
    echo "   SSH: ssh -i $KEY_PATH ubuntu@${PUBLIC_IP}"
    echo ""
    log_info "📊 View Logs:"
    echo "   ssh -i $KEY_PATH ubuntu@${PUBLIC_IP} 'cd ~/magpie-backend && docker compose logs -f'"
    echo ""
    log_info "🛑 Teardown:"
    echo "   ./destroy.sh"
    echo ""
    log_warning "💰 Spot Instance Cost: ~\$0.40-0.60/hour (auto-terminated if reclaimed)"
    echo ""
}

main "$@"
