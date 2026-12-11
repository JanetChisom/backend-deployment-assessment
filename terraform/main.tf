# Configure Terraform settings and declare the AWS provider plugin
terraform {
  required_version = ">= 1.5.0" # Minimum Terraform CLI version required

  required_providers {
    aws = {
      source  = "hashicorp/aws" # Official AWS provider from HashiCorp
      version = "~> 5.0"        # Allow any 5.x version of the AWS provider
    }
  }
}

# Set the AWS region where resources will be created (value comes from variables.tf)
provider "aws" {
  region = var.aws_region
}

# Fetch all active Availability Zones (data centers) in the selected AWS region
data "aws_availability_zones" "available" {
  state = "available"
}

# Dynamically look up the newest official Amazon Linux 2 AMI ID
data "aws_ami" "amazon_linux_2" {
  most_recent = true       # Pick the most recent build
  owners      = ["amazon"] # Only trust official images owned by Amazon

  filter {
    name   = "name"
    values = ["amzn2-ami-hvm-*-x86_64-gp2"] # Standard 64-bit Amazon Linux 2 HVM image
  }
}

# ==========================================
# 1. NETWORKING
# ==========================================

# Create our isolated Virtual Private Cloud (VPC)
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr # IP range for the entire VPC (10.0.0.0/16)
  enable_dns_hostnames = true         # Assign public DNS hostnames to instances with public IPs
  enable_dns_support   = true         # Enable AWS internal DNS resolution inside the VPC

  tags = {
    Name = "startuptech-vpc" # Required VPC Name tag
  }
}

# Create an Internet Gateway so public subnets can communicate with the internet
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id # Attach the Internet Gateway to startuptech-vpc

  tags = {
    Name = "startuptech-igw"
  }
}

# Create 2 Public Subnets across 2 different Availability Zones (for ALB and Bastion)
resource "aws_subnet" "public" {
  count                   = 2                                                        # Create 2 subnets using a loop
  vpc_id                  = aws_vpc.main.id                                          # Place inside startuptech-vpc
  cidr_block              = var.public_subnet_cidrs[count.index] 
  availability_zone       = data.aws_availability_zones.available.names[count.index] # Spread across AZ 1 and AZ 2
  map_public_ip_on_launch = true                                                     # Automatically give public IPs to instances launched here

  tags = {
    Name = "startuptech-public-subnet-${count.index + 1}" # Tags: subnet-1 and subnet-2
  }
}

# Create 2 Private Subnets across 2 different Availability Zones (for Backend and MongoDB)
resource "aws_subnet" "private" {
  count             = 2                                                        # Create 2 subnets using a loop
  vpc_id            = aws_vpc.main.id                                          # Place inside startuptech-vpc
  cidr_block        = var.private_subnet_cidrs[count.index]                    # 10.0.10.0/24 and 10.0.20.0/24
  availability_zone = data.aws_availability_zones.available.names[count.index] # Spread across AZ 1 and AZ 2

  tags = {
    Name = "startuptech-private-subnet-${count.index + 1}" # Tags: subnet-1 and subnet-2
  }
}

# Allocate a static Elastic IP address for the NAT Gateway
resource "aws_eip" "nat" {
  domain = "vpc" # Reserve this Elastic IP for use inside a VPC

  tags = {
    Name = "startuptech-nat-eip"
  }
}

# Create a NAT Gateway in Public Subnet 1 so private instances can reach the internet outbound
resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id          # Attach the static Elastic IP reserved above
  subnet_id     = aws_subnet.public[0].id # NAT Gateway must live in a public subnet

  tags = {
    Name = "startuptech-nat-gw"
  }

  depends_on = [aws_internet_gateway.igw] # Ensure the Internet Gateway is created first
}

# Create a Route Table for Public Subnets
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"                  # Send all external internet traffic...
    gateway_id = aws_internet_gateway.igw.id  # ...directly to the Internet Gateway
  }

  tags = {
    Name = "startuptech-public-rt"
  }
}

# Associate both Public Subnets with the Public Route Table
resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# Create a Route Table for Private Subnets
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"            # Send all outbound internet traffic from private servers...
    nat_gateway_id = aws_nat_gateway.nat.id # ...one-way through the NAT Gateway
  }

  tags = {
    Name = "startuptech-private-rt"
  }
}

# Associate both Private Subnets with the Private Route Table
resource "aws_route_table_association" "private" {
  count          = 2
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

# ==========================================
# 2. SECURITY GROUPS (VIRTUAL FIREWALLS)
# ==========================================

# Security Group for the Application Load Balancer (public entry point)
resource "aws_security_group" "alb" {
  name        = "startuptech-alb-sg"
  description = "Allow HTTP (80) and HTTPS (443) from anywhere"
  vpc_id      = aws_vpc.main.id

  ingress { # Inbound rule 1: Allow HTTP on port 80
    description = "HTTP from internet"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Open to all IPv4 addresses
  }

  ingress { # Inbound rule 2: Allow HTTPS on port 443
    description = "HTTPS from internet"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Open to all IPv4 addresses
  }

  egress { # Outbound rule: Allow all outbound traffic
    from_port   = 0
    to_port     = 0
    protocol    = "-1" # "-1" means all protocols and ports
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "startuptech-alb-sg"
  }
}

# Security Group for the Bastion Host (SSH jump box)
resource "aws_security_group" "bastion" {
  name        = "startuptech-bastion-sg"
  description = "Allow SSH (22) from current IP only"
  vpc_id      = aws_vpc.main.id

  ingress { # Inbound rule: Only allow SSH (port 22) from your personal public IP
    description = "SSH from my IP"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip] # Restricted strictly to your IP CIDR
  }

  egress { # Outbound rule: Allow SSH connections out to private EC2 servers
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "startuptech-bastion-sg"
  }
}

# Security Group for the Backend API EC2 Server
resource "aws_security_group" "backend" {
  name        = "startuptech-backend-sg"
  description = "Allow HTTP (8080) from ALB SG and SSH (22) from Bastion SG"
  vpc_id      = aws_vpc.main.id

  ingress { # Inbound rule 1: Only accept port 8080 requests coming from the ALB
    description     = "App traffic from ALB"
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id] # Locked to ALB Security Group
  }

  ingress { # Inbound rule 2: Only accept SSH (port 22) coming from the Bastion Host
    description     = "SSH from Bastion"
    from_port       = 22
    to_port         = 22
    protocol        = "tcp"
    security_groups = [aws_security_group.bastion.id] # Locked to Bastion Security Group
  }

  egress { # Outbound rule: Allow Docker pulls, Git clone, and MongoDB access
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "startuptech-backend-sg"
  }
}

# Security Group for the MongoDB EC2 Server
resource "aws_security_group" "mongodb" {
  name        = "startuptech-mongodb-sg"
  description = "Allow MongoDB (27017) from Backend SG only"
  vpc_id      = aws_vpc.main.id

  ingress { # Inbound rule: Only accept MongoDB (port 27017) from the Backend Server
    description     = "MongoDB from Backend"
    from_port       = 27017
    to_port         = 27017
    protocol        = "tcp"
    security_groups = [aws_security_group.backend.id] # Locked to Backend Security Group
  }

  egress { # Outbound rule: Allow package downloads during setup
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "startuptech-mongodb-sg"
  }
}

# ==========================================
# 3. EC2 INSTANCES
# ==========================================

# Bastion Host EC2 (lives in Public Subnet 1 so you can SSH into it from your laptop)
resource "aws_instance" "bastion" {
  ami                    = data.aws_ami.amazon_linux_2.id   # Latest Amazon Linux 2 AMI
  instance_type          = var.instance_type                # t3.micro
  subnet_id              = aws_subnet.public[0].id          # Placed in Public Subnet 1
  vpc_security_group_ids = [aws_security_group.bastion.id]  # Protected by Bastion Security Group
  key_name               = var.key_name                     # EC2 Key Pair for SSH authentication

  tags = {
    Name = "startuptech-bastion"
  }
}

# Static Elastic IP attached to the Bastion Host so its public IP never changes
resource "aws_eip" "bastion" {
  instance = aws_instance.bastion.id # Attach to the Bastion EC2 instance
  domain   = "vpc"

  tags = {
    Name = "startuptech-bastion-eip"
  }
}

# Backend API EC2 (lives in Private Subnet 1, hidden from direct internet access)
resource "aws_instance" "backend" {
   ami                    = data.aws_ami.amazon_linux_2.id                      # Latest Amazon Linux 2 AMI
   instance_type          = var.instance_type                                   # t3.micro
   subnet_id              = aws_subnet.private[0].id                            # Placed in Private Subnet 1
   vpc_security_group_ids = [aws_security_group.backend.id]                     # Protected by Backend Security Group
    key_name               = var.key_name                                        # EC2 Key Pair for SSH via Bastion
   user_data              = file("${path.module}/user_data/backend_setup.sh")   # Run Docker install script on first boot
tags = {
Name = "startuptech-backend"
}
}

# M EC2 (lives in Private Subnet 2, hidden from direct internet access)

resource "aws_instance" "mongodb" {
ami                    = data.aws_ami.amazon_linux_2.id                      # Latest Amazon Linux 2 AMI
instance_type          = var.instance_type                                   # t3.micro
subnet_id              = aws_subnet.private[1].id                            # Placed in Private Subnet 2
vpc_security_group_ids = [aws_security_group.mongodb.id]                     # Protected by MongoDB Security Group
key_name               = var.key_name                                        # EC2 Key Pair for SSH via Bastion
user_data              = file("${path.module}/user_data/mongodb_setup.sh")   # Run MongoDB install script on first boot
tags = {
Name = "startuptech-mongodb"
}
}


# 4. APPLICATION LOAD BALANCER (ALB)


#Public Application Load Balancer spanning both Public Subnets

resource "aws_lb" "main" {
name               = "startuptech-alb"
internal           = false                        # Internet-facing load balancer
load_balancer_type = "application"                # HTTP/HTTPS Application Load Balancer
security_groups    = [aws_security_group.alb.id]  # Protected by ALB Security Group
subnets            = aws_subnet.public[*].id      # Must span at least 2 public subnets in different AZs
tags = {
Name = "startuptech-alb"
}
}

#Target Group pointing to the Backend EC2 on port 8080

resource "aws_lb_target_group" "backend" {
name     = "startuptech-backend-tg"
port     = 8080             # Port where the Dockerized Go API listens
protocol = "HTTP"
vpc_id   = aws_vpc.main.id
health_check {
path                = "/health" # Endpoint the ALB pings to verify app health
protocol            = "HTTP"
port                = "8080"
healthy_threshold   = 2         # 2 consecutive 200 OKs mark the server Healthy
unhealthy_threshold = 3         # 3 consecutive failures mark the server Unhealthy
timeout             = 5         # Wait up to 5 seconds per health check
interval            = 30        # Check every 30 seconds
matcher             = "200"     # Expect HTTP 200 status code
}
tags = {
Name = "startuptech-backend-tg"
}
}

#Register the Backend EC2 instance inside the Target Group

resource "aws_lb_target_group_attachment" "backend" {
target_group_arn = aws_lb_target_group.backend.arn # Target group defined above
target_id        = aws_instance.backend.id         # Backend EC2 instance ID
port             = 8080
}

#HTTP Listener on port 80 forwarding all incoming web traffic to the Backend Target Group

resource "aws_lb_listener" "http" {
load_balancer_arn = aws_lb.main.arn # Attach to startuptech-alb
port              = 80              # Listen on standard HTTP port 80
protocol          = "HTTP"
default_action {
type             = "forward"                         # Forward requests...
target_group_arn = aws_lb_target_group.backend.arn   # ...to the Backend Target Group
}
}