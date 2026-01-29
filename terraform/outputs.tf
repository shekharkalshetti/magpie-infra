# ============================================
# Magpie AI - Terraform Outputs
# ============================================

output "instance_id" {
  description = "EC2 instance ID"
  value       = aws_spot_instance_request.magpie.spot_instance_id
}

output "public_ip" {
  description = "Public IP address"
  value       = aws_spot_instance_request.magpie.public_ip
}

output "spot_request_id" {
  description = "Spot instance request ID"
  value       = aws_spot_instance_request.magpie.id
}

output "ami_id" {
  description = "AMI ID used"
  value       = data.aws_ami.ubuntu.id
}

output "ssh_command" {
  description = "SSH command to connect"
  value       = "ssh -i ~/.ssh/${var.key_name}.pem ubuntu@${aws_spot_instance_request.magpie.public_ip}"
}

output "api_url" {
  description = "API documentation URL"
  value       = "http://${aws_spot_instance_request.magpie.public_ip}/docs"
}

output "health_url" {
  description = "Health check URL"
  value       = "http://${aws_spot_instance_request.magpie.public_ip}/health"
}

output "api_direct_url" {
  description = "Direct API URL (port 8000)"
  value       = "http://${aws_spot_instance_request.magpie.public_ip}:8000"
}

output "credentials_command" {
  description = "Command to view admin credentials"
  value       = "ssh -i ~/.ssh/${var.key_name}.pem ubuntu@${aws_spot_instance_request.magpie.public_ip} cat ~/magpie-credentials.txt"
}

output "deployment_summary" {
  description = "Deployment summary"
  value = <<-EOT
  
  🎉 Magpie AI Deployment Complete!
  
  📍 Instance Details:
     Instance ID: ${aws_spot_instance_request.magpie.spot_instance_id}
     Public IP:   ${aws_spot_instance_request.magpie.public_ip}
     SSH Key:     ~/.ssh/${var.key_name}.pem
  
  🔗 Access Points:
     API Docs:    http://${aws_spot_instance_request.magpie.public_ip}/docs
     Health:      http://${aws_spot_instance_request.magpie.public_ip}/health
     Direct API:  http://${aws_spot_instance_request.magpie.public_ip}:8000
  
  📊 View Logs:
     ssh -i ~/.ssh/${var.key_name}.pem ubuntu@${aws_spot_instance_request.magpie.public_ip} 'cd ~/magpie-backend && docker compose logs -f'
  
  🔑 Get Admin Credentials:
     ssh -i ~/.ssh/${var.key_name}.pem ubuntu@${aws_spot_instance_request.magpie.public_ip} cat ~/magpie-credentials.txt
  
  🛑 Teardown:
     terraform destroy
  
  💰 Estimated Cost: ~$0.40-0.60/hour
  EOT
}
