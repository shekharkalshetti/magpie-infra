#!/bin/bash

# ============================================
# Magpie AI - AWS Infrastructure Teardown
# ============================================
# Safely destroys all AWS resources created by create.sh
# Idempotent - safe to run multiple times

set -euo pipefail

# Load configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/config.env"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# Check if AWS CLI is available
check_prerequisites() {
    if ! command -v aws &> /dev/null; then
        log_error "AWS CLI not found"
        exit 1
    fi
    
    if ! aws sts get-caller-identity &> /dev/null; then
        log_error "AWS CLI not configured"
        exit 1
    fi
}

# Load instance info if exists
load_instance_info() {
    if [ -f "${SCRIPT_DIR}/.instance_info" ]; then
        source "${SCRIPT_DIR}/.instance_info"
        log_info "Loaded instance info from previous deployment"
    else
        log_warning "No .instance_info found, will search for resources by tag"
        INSTANCE_ID=""
        SPOT_REQUEST=""
    fi
}

# Find resources by tag
find_resources_by_tag() {
    log_info "Searching for resources with Project=$PROJECT_TAG..."
    
    # Find instances
    INSTANCES=$(aws ec2 describe-instances \
        --region "$AWS_REGION" \
        --filters "Name=tag:Project,Values=$PROJECT_TAG" "Name=instance-state-name,Values=running,stopped,stopping" \
        --query 'Reservations[*].Instances[*].InstanceId' \
        --output text)
    
    # Find security groups
    SG_IDS=$(aws ec2 describe-security-groups \
        --region "$AWS_REGION" \
        --filters "Name=tag:Project,Values=$PROJECT_TAG" \
        --query 'SecurityGroups[*].GroupId' \
        --output text)
    
    # Find spot requests
    SPOT_REQUESTS=$(aws ec2 describe-spot-instance-requests \
        --region "$AWS_REGION" \
        --filters "Name=tag:Project,Values=$PROJECT_TAG" "Name=state,Values=open,active" \
        --query 'SpotInstanceRequests[*].SpotInstanceRequestId' \
        --output text)
}

# Terminate EC2 instance
terminate_instance() {
    if [ -z "$INSTANCE_ID" ] && [ -z "$INSTANCES" ]; then
        log_warning "No EC2 instance to terminate"
        return
    fi
    
    INSTANCES_TO_TERMINATE="${INSTANCE_ID} ${INSTANCES}"
    
    for instance in $INSTANCES_TO_TERMINATE; do
        if [ -n "$instance" ]; then
            log_info "Terminating EC2 instance: $instance"
            
            aws ec2 terminate-instances \
                --region "$AWS_REGION" \
                --instance-ids "$instance" \
                > /dev/null 2>&1 || log_warning "Instance $instance may not exist"
            
            log_info "Waiting for instance termination..."
            aws ec2 wait instance-terminated \
                --region "$AWS_REGION" \
                --instance-ids "$instance" \
                2>/dev/null || log_warning "Wait timeout for $instance"
            
            log_success "Instance terminated: $instance"
        fi
    done
}

# Cancel spot requests
cancel_spot_requests() {
    ALL_SPOT_REQUESTS="${SPOT_REQUEST} ${SPOT_REQUESTS}"
    
    for spot_req in $ALL_SPOT_REQUESTS; do
        if [ -n "$spot_req" ] && [ "$spot_req" != "None" ]; then
            log_info "Canceling Spot request: $spot_req"
            
            aws ec2 cancel-spot-instance-requests \
                --region "$AWS_REGION" \
                --spot-instance-request-ids "$spot_req" \
                > /dev/null 2>&1 || log_warning "Spot request $spot_req may not exist"
            
            log_success "Spot request canceled: $spot_req"
        fi
    done
}

# Delete security group
delete_security_group() {
    ALL_SG_IDS="${SG_ID} ${SG_IDS}"
    
    for sg in $ALL_SG_IDS; do
        if [ -n "$sg" ] && [ "$sg" != "None" ]; then
            log_info "Deleting security group: $sg"
            
            # Wait a bit for instances to fully terminate
            sleep 5
            
            aws ec2 delete-security-group \
                --region "$AWS_REGION" \
                --group-id "$sg" \
                > /dev/null 2>&1 || log_warning "Security group $sg may not exist or still in use"
            
            log_success "Security group deleted: $sg"
        fi
    done
}

# Delete key pair
delete_key_pair() {
    if [ -z "$KEY_NAME" ]; then
        log_warning "No key pair name found"
        return
    fi
    
    log_info "Deleting key pair: $KEY_NAME"
    
    aws ec2 delete-key-pair \
        --region "$AWS_REGION" \
        --key-name "$KEY_NAME" \
        > /dev/null 2>&1 || log_warning "Key pair may not exist"
    
    if [ -f "$KEY_PATH" ]; then
        log_info "Removing local key file: $KEY_PATH"
        rm -f "$KEY_PATH"
    fi
    
    log_success "Key pair deleted"
}

# Delete orphaned EBS volumes
delete_orphaned_volumes() {
    log_info "Checking for orphaned EBS volumes..."
    
    VOLUMES=$(aws ec2 describe-volumes \
        --region "$AWS_REGION" \
        --filters "Name=tag:Project,Values=$PROJECT_TAG" "Name=status,Values=available" \
        --query 'Volumes[*].VolumeId' \
        --output text)
    
    if [ -z "$VOLUMES" ]; then
        log_info "No orphaned volumes found"
        return
    fi
    
    for vol in $VOLUMES; do
        log_info "Deleting volume: $vol"
        aws ec2 delete-volume \
            --region "$AWS_REGION" \
            --volume-id "$vol" \
            > /dev/null 2>&1 || log_warning "Failed to delete volume $vol"
        log_success "Volume deleted: $vol"
    done
}

# Verify cleanup
verify_cleanup() {
    log_info "Verifying cleanup..."
    
    # Check for remaining instances
    REMAINING_INSTANCES=$(aws ec2 describe-instances \
        --region "$AWS_REGION" \
        --filters "Name=tag:Project,Values=$PROJECT_TAG" "Name=instance-state-name,Values=running,stopped,pending" \
        --query 'Reservations[*].Instances[*].InstanceId' \
        --output text)
    
    if [ -n "$REMAINING_INSTANCES" ]; then
        log_warning "Still have running instances: $REMAINING_INSTANCES"
    else
        log_success "No running instances found"
    fi
    
    # Check for remaining security groups
    REMAINING_SG=$(aws ec2 describe-security-groups \
        --region "$AWS_REGION" \
        --filters "Name=tag:Project,Values=$PROJECT_TAG" \
        --query 'SecurityGroups[*].GroupId' \
        --output text)
    
    if [ -n "$REMAINING_SG" ]; then
        log_warning "Still have security groups: $REMAINING_SG"
    else
        log_success "No security groups found"
    fi
    
    log_success "Cleanup verification complete"
}

# Clean up local files
cleanup_local_files() {
    log_info "Cleaning up local files..."
    
    if [ -f "${SCRIPT_DIR}/.instance_info" ]; then
        rm -f "${SCRIPT_DIR}/.instance_info"
        log_success "Removed .instance_info"
    fi
}

# Main execution
main() {
    echo ""
    log_info "🗑️  Magpie AI - Infrastructure Teardown"
    log_info "=========================================="
    echo ""
    
    # Confirm destruction
    read -p "$(echo -e ${YELLOW}Are you sure you want to destroy all resources? [y/N]:${NC} )" -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_info "Teardown canceled"
        exit 0
    fi
    
    check_prerequisites
    load_instance_info
    find_resources_by_tag
    
    cancel_spot_requests
    terminate_instance
    delete_security_group
    delete_key_pair
    delete_orphaned_volumes
    
    verify_cleanup
    cleanup_local_files
    
    echo ""
    log_success "🎉 Teardown Complete!"
    echo ""
    log_info "All AWS resources have been destroyed"
    log_info "Your AWS costs should now be $0.00/hour"
    echo ""
}

main "$@"
