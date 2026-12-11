#!/bin/bash
# Exit immediately if any command returns an error
set -e

# Create the official MongoDB 7.0 YUM repository file for Amazon Linux 2
cat << 'REPO' > /etc/yum.repos.d/mongodb-org-7.0.repo
[mongodb-org-7.0]
name=MongoDB Repository
baseurl=https://mongodb.org
gpgcheck=1
enabled=1
gpgkey=https://mongodb.com
REPO

# Install the MongoDB server package
yum install -y mongodb-org

# Update bindIp from localhost (127.0.0.1) to 0.0.0.0 so VPC traffic (protected by Security Group) can connect
sed -i 's/127.0.0.1/0.0.0.0/g' /etc/mongod.conf

# Start MongoDB now and configure it to auto-start on reboot
systemctl start mongod
systemctl enable mongod
