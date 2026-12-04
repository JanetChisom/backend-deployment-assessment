variable "aws_region"{
    description="AWS region where infrastructure will be provisioned"
    type=string
    default = "us-east-1"
}

variable "vpc_cidr"{
    description="CIDR block for startuptech-vpc"
    type=string
    default= "10.0.0.0/16"
}

variable "public_subnet_cidrs"{
    description="CIDR blocck for two public subnets"
    type=list(string)
    default=["10.0.1.0/24", "10.0.2.0/24"]
}

variable "private_subnet_cidrs"{
    description="CIDR block for two private subnets"
    type=list(string)
    default=["10.0.10.0/24", "10.0.20.0/24"]
}

variable "instance_type" {
    description="EC2 instance type"
    type=string
    default="t3.micro"
}

variable "my_ip" {
    description="My IP address to allow SSH access"
    type= string
}
variable "key_name" {
  description = "Name of an existing AWS EC2 Key Pair for SSH access"
  type        = string
}