# Output the VPC ID after creation
output "vpc_id" {
  description = "ID of the startuptech-vpc"
  value       = aws_vpc.main.id
}

# Output the public DNS URL of the Application Load Balancer
output "alb_dns_name" {
  description = "DNS name of the Application Load Balancer"
  value       = aws_lb.main.dns_name
}

# Output the static public Elastic IP of the Bastion Host
output "bastion_public_ip" {
  description = "Elastic IP address of the Bastion host"
  value       = aws_eip.bastion.public_ip
}

# Output the private IP of the Backend EC2 (needed to SSH from Bastion to Backend)
output "backend_private_ip" {
  description = "Private IP address of the Backend EC2 instance"
  value       = aws_instance.backend.private_ip
}
