# MuchTodo Backend Deployment on AWS (Terraform & Docker)

This repository contains the Infrastructure as Code (**Terraform**), multi-stage **Docker** containerization, deployment runbook, and verification evidence for deploying the **MuchTodo** Golang REST API and **MongoDB** database on AWS using a secure, multi-tier VPC architecture.

---

## 1. Architecture Overview

```text
                             Internet
                                │
                                ▼
   ┌────────────────────────────────────────────────────────┐
   │  Application Load Balancer (startuptech-alb)           │
   │  Public Subnets: 10.0.1.0/24 (AZ-1), 10.0.2.0/24 (AZ-2)│
   │  Listener: HTTP :80 ──► Target Group :8080             │
   └────────────────────────────┬───────────────────────────┘
                                │
                                ▼
   ┌────────────────────────────────────────────────────────┐
   │  Backend EC2 Instance (startuptech-backend)            │
   │  Private Subnet 1: 10.0.10.0/24                        │
   │  Docker Compose: muchtodo-api (:8080) + mongodb (:27017)│
   └────────────────────────────┬───────────────────────────┘
                                │
                 ┌──────────────┴──────────────┐
                 ▼                             ▼
   ┌──────────────────────────┐  ┌──────────────────────────┐
   │  MongoDB EC2 Instance    │  │  NAT Gateway             │
   │  Private Subnet 2        │  │  Public Subnet 1         │
   │  10.0.20.0/24 (:27017)   │  │  (Outbound Internet)     │
   └──────────────────────────┘  └──────────────────────────┘

   ┌────────────────────────────────────────────────────────┐
   │  Bastion Host EC2 (startuptech-bastion)                │
   │  Public Subnet 1: 10.0.1.0/24 (Elastic IP)             │
   │  SSH Jump Box: Port 22 restricted to Admin IP CIDR     │
   └────────────────────────────────────────────────────────┘
```

### Security & Design Highlights
* **Network Isolation:** Only the Application Load Balancer (ALB) and Bastion Host reside in public subnets. Application and database servers live in private subnets across two Availability Zones (`us-east-1a` and `us-east-1b`) with zero direct inbound internet access.
* **Least-Privilege Security Groups:**
  * `startuptech-alb-sg`: Allows HTTP (`80`) and HTTPS (`443`) from `0.0.0.0/0`.
  * `startuptech-bastion-sg`: Allows SSH (`22`) strictly from the administrator's IP CIDR.
  * `startuptech-backend-sg`: Allows HTTP (`8080`) only from `startuptech-alb-sg` and SSH (`22`) only from `startuptech-bastion-sg`.
  * `startuptech-mongodb-sg`: Allows MongoDB (`27017`) strictly from `startuptech-backend-sg`.
* **Optimized Multi-Stage Container:** Builds the Go binary in `golang:1.25-alpine` and packages only the compiled static binary into a minimal `alpine:3.22` runtime image (~30 MB compressed) running as a non-root user (`appuser`) with built-in `/health` checks.

---

## 2. Repository Structure

```text
backend-deployment-assessment/
├── Server/MuchToDo/              # Golang backend application source code
├── Dockerfile                    # Multi-stage production container build
├── docker-compose.yml            # Multi-container orchestration (API + MongoDB)
├── .dockerignore                 # Excludes build context bloat
├── .gitignore                    # Excludes secrets (.env, terraform.tfvars)
├── README.md                     # Architecture & complete step-by-step runbook
├── terraform/
│   ├── main.tf                   # VPC, Subnets, IGW, NAT GW, SGs, EC2, ALB
│   ├── variables.tf              # Configurable input variables
│   ├── outputs.tf                # VPC ID, ALB DNS, Bastion & Backend IPs
│   ├── terraform.tfvars.example  # Sample variable template
│   └── user_data/
│       ├── backend_setup.sh      # Automated Git, Docker & Compose setup
│       └── mongodb_setup.sh      # Automated MongoDB 7.0 setup
└── evidence/                     # 14 deployment & verification screenshots
```

---

## 3. Complete Step-by-Step Deployment Runbook

### Phase 1: Local Docker Build & Verification
1. Create a local `.env` file in the project root:
   ```env
   PORT=8080
   MONGO_URI=mongodb://mongodb:27017
   DB_NAME=much_todo_db
   JWT_SECRET_KEY=super-secret-assessment-key-1234567890
   JWT_EXPIRATION_HOURS=72
   ENABLE_CACHE=false
   LOG_LEVEL=INFO
   LOG_FORMAT=json
   ```
2. Build and verify the containers locally:
   ```powershell
   docker compose up -d --build
   docker compose ps
   curl.exe -i http://localhost:8080/health
   ```
   *Expected response:* `HTTP/1.1 200 OK` with `{"cache":"disabled","database":"ok"}`.

---

### Phase 2: Provision AWS Infrastructure with Terraform
1. Navigate to `terraform/` and create `terraform.tfvars` from the example template:
   ```powershell
   cd terraform
   Copy-Item terraform.tfvars.example terraform.tfvars
   ```
2. Edit `terraform.tfvars` with your current public IP (`/32`) and EC2 Key Pair name:
   ```hcl
   aws_region           = "us-east-1"
   vpc_cidr             = "10.0.0.0/16"
   public_subnet_cidrs  = ["10.0.1.0/24", "10.0.2.0/24"]
   private_subnet_cidrs = ["10.0.10.0/24", "10.0.20.0/24"]
   instance_type        = "t3.micro"
   my_ip                = "YOUR_PUBLIC_IP/32"
   key_name             = "ansible-key"
   ```
3. Export your AWS credentials in PowerShell and apply Terraform:
   ```powershell
   \$env:AWS_ACCESS_KEY_ID="YOUR_ACCESS_KEY_ID"
   \$env:AWS_SECRET_ACCESS_KEY="YOUR_SECRET_ACCESS_KEY"
   \$env:AWS_DEFAULT_REGION="us-east-1"

   terraform init
   terraform plan
   terraform apply -auto-approve
   ```

---

### Phase 3: Deploy Application to Private Backend EC2 via Bastion

#### Step A: Connect to Backend EC2 Through the Bastion Host
```powershell
ssh -i "C:\Users\PC\Downloads\ansible-key.pem" `
  -o StrictHostKeyChecking=no `
  -o ServerAliveInterval=15 `
  -o ProxyCommand="ssh -i C:\Users\PC\Downloads\ansible-key.pem -o StrictHostKeyChecking=no -o ServerAliveInterval=15 -W %h:%p ec2-user@<BASTION_PUBLIC_IP>" `
  ec2-user@<BACKEND_PRIVATE_IP>
```

#### Step B: Install Docker, Docker Compose & Clone Repo on EC2
```bash
sudo yum update -y
sudo yum install -y git docker
sudo systemctl start docker && sudo systemctl enable docker
sudo usermod -aG docker ec2-user

sudo mkdir -p /usr/local/lib/docker/cli-plugins
GH="https://github.com"
REPO="docker/compose/releases/download/v2.32.4"
FILE="docker-compose-linux-\$(uname -m)"
sudo curl -fSL "\${GH}/REPO/{FILE}" -o /usr/local/lib/docker/cli-plugins/docker-compose
sudo chmod +x /usr/local/lib/docker/cli-plugins/docker-compose

git clone https://github.com
cd backend-deployment-assessment

cat << 'EOF' > .env
PORT=8080
MONGO_URI=mongodb://mongodb:27017
DB_NAME=much_todo_db
JWT_SECRET_KEY=super-secret-assessment-key-1234567890
JWT_EXPIRATION_HOURS=72
ENABLE_CACHE=false
LOG_LEVEL=INFO
LOG_FORMAT=json
EOF
```

#### Step C: Transfer Pre-Built Image & Start Containers
1. **On your local machine (PowerShell):**
   ```powershell
   docker save -o muchtodo-api.tar muchtodo-api:latest

   scp -i "C:\Users\PC\Downloads\ansible-key.pem" `
     -o StrictHostKeyChecking=no `
     -o ProxyCommand="ssh -i C:\Users\PC\Downloads\ansible-key.pem -o StrictHostKeyChecking=no -W %h:%p ec2-user@<BASTION_PUBLIC_IP>" `
     muchtodo-api.tar ec2-user@<BACKEND_PRIVATE_IP>:~/

   Remove-Item muchtodo-api.tar
   ```
2. **Load and start containers on Backend EC2:**
   ```bash
   sudo docker load -i ~/muchtodo-api.tar
   cd ~/backend-deployment-assessment
   sed -i 's|build: \.|image: muchtodo-api:latest|' docker-compose.yml
   sudo docker compose up -d --no-build
   sudo docker compose ps
   ```

---

### Phase 4: Verify Production Endpoint via ALB
```bash
curl -i http://<ALB_DNS_NAME>/health
# Expected: HTTP/1.1 200 OK -> {"cache":"disabled","database":"ok"}
```

---

### Phase 5: Tear Down AWS Infrastructure
```powershell
cd terraform
terraform destroy -auto-approve
```

---

## 4. Lessons Learned & Troubleshooting Notes
* **Windows OpenSSH ProxyJump (`-J`):** Using `-o ProxyCommand="ssh -i <key.pem> -W %h:%p ..."` ensures the private key is forwarded to both the Bastion hop and the private Backend EC2 instance.
* **Dynamic Mobile CGNAT IPs:** Updating `my_ip` in `terraform.tfvars` and running `terraform apply -auto-approve` refreshes the Bastion security group rule when mobile ISP IPs rotate.
* **Memory Constraints on `t3.micro`:** Pre-building the multi-stage image locally and transferring via `docker save` + `scp` avoids out-of-memory stalls during Go compilation on 1 GB RAM instances.

---

## 5. Verification Evidence (`evidence/`)
All 14 deployment screenshots are archived in the `evidence/` directory covering Terraform execution (`01`–`03`), AWS Console resources (`04`–`08`), local Docker Compose (`09`–`11`), and live EC2/ALB deployment (`12`–`14`).
