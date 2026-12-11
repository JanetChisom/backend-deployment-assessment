##!/bin/bash
# Exit immediately if any command returns an error
set -e

# Update all installed Amazon Linux 2 packages
yum update -y

# Install Git (to clone the repo) and Docker
yum install -y git docker

# Start the Docker service now and configure it to auto-start on reboot
systemctl start docker
systemctl enable docker

# Add ec2-user to the docker group so docker commands run without sudo
usermod -aG docker ec2-user

# Create the Docker CLI plugins directory and download Docker Compose v2
mkdir -p /usr/local/lib/docker/cli-plugins
curl -SL "https://github.com" \
  -o /usr/local/lib/docker/cli-plugins/docker-compose

# Grant execute permissions to the Docker Compose binary
chmod +x /usr/local/lib/docker/cli-plugins/docker-compose
