#!/bin/bash
# First start of the server (Ubuntu 24.04): Docker, room to build in, and security updates by themselves.
# Safe to run again. Log: /var/log/cloud-init-output.log
set -euxo pipefail
export DEBIAN_FRONTEND=noninteractive

# Building the website takes more memory for a moment than running it.
if [[ ! -f /swapfile ]]; then
  fallocate -l 4G /swapfile
  chmod 600 /swapfile
  mkswap /swapfile
  echo '/swapfile none swap sw 0 0' >>/etc/fstab
fi
swapon -a
cat >/etc/sysctl.d/90-jwallet.conf <<'SYSCTL'
vm.max_map_count = 262144
vm.swappiness = 10
SYSCTL
sysctl --system

apt-get update
apt-get install -y docker.io docker-buildx docker-compose-v2 unattended-upgrades
# Container logs would otherwise grow until the disk is full.
mkdir -p /etc/docker
echo '{ "log-driver": "json-file", "log-opts": { "max-size": "10m", "max-file": "3" } }' >/etc/docker/daemon.json
systemctl enable docker
systemctl restart docker
mkdir -p /srv/jwallet
touch /srv/jwallet/ready
