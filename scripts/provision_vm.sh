#!/usr/bin/env bash
set -euo pipefail

APP_DIR="/opt/tynbook"
DEPLOY_USER="${SUDO_USER:-$USER}"

if [[ "$EUID" -ne 0 ]]; then
  echo "Error: Please run this script with sudo or as root (e.g., sudo ./scripts/provision-vm.sh)"
  exit 1
fi

echo "=== [1/5] Updating system packages & installing Docker ==="
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y ca-certificates curl openssl ufw

if ! command -v docker &> /dev/null; then
  apt-get install -y docker.io docker-compose-v2
  systemctl enable --now docker
  echo "Docker Engine and Compose v2 installed."
else
  systemctl enable --now docker
  echo "Docker is already installed ($(docker --version))."
fi

# Ensure Docker Compose v2 plugin is available
if ! docker compose version &> /dev/null; then
  apt-get install -y docker-compose-v2
fi

# Add non-root deploy user to docker group if applicable
if [[ "$DEPLOY_USER" != "root" ]] && id "$DEPLOY_USER" &>/dev/null; then
  usermod -aG docker "$DEPLOY_USER"
  echo "Added $DEPLOY_USER to the docker group."
fi

echo "=== [2/5] Configuring UFW firewall (Ports 22 & 80 only) ==="
ufw allow OpenSSH
ufw allow 80/tcp
ufw --force enable
ufw status numbered

echo "=== [3/5] Creating deployment directories at $APP_DIR ==="
mkdir -p "$APP_DIR/backend" "$APP_DIR/scripts"
chown -R "$DEPLOY_USER:$DEPLOY_USER" "$APP_DIR"

echo "=== [4/5] Scaffolding root .env (if not present) ==="
if [[ ! -f "$APP_DIR/.env" ]]; then
  DB_PASS=$(openssl rand -hex 16)
  DB_ROOT_PASS=$(openssl rand -hex 20)

  cat > "$APP_DIR/.env" <<EOF
IMAGE_TAG=initial
DB_DATABASE=tynbook
DB_USERNAME=tynbook_user
DB_PASSWORD=${DB_PASS}
DB_ROOT_PASSWORD=${DB_ROOT_PASS}
EOF

  chmod 600 "$APP_DIR/.env"
  chown "$DEPLOY_USER:$DEPLOY_USER" "$APP_DIR/.env"
  echo "Created $APP_DIR/.env with generated database credentials."
else
  echo "$APP_DIR/.env already exists — preserving existing values."
fi

echo "=== [5/5] Scaffolding backend/.env (if not present) ==="
if [[ ! -f "$APP_DIR/backend/.env" ]]; then
  # Read DB credentials from root .env so both files stay in sync
  DB_DATABASE=$(grep '^DB_DATABASE=' "$APP_DIR/.env" | cut -d'=' -f2)
  DB_USERNAME=$(grep '^DB_USERNAME=' "$APP_DIR/.env" | cut -d'=' -f2)
  DB_PASSWORD=$(grep '^DB_PASSWORD=' "$APP_DIR/.env" | cut -d'=' -f2)
  APP_KEY="base64:$(openssl rand -base64 32)"
  PUBLIC_IP=$(curl -s --max-time 5 ifconfig.me || hostname -I | awk '{print $1}')

  cat > "$APP_DIR/backend/.env" <<EOF
APP_NAME=Tynbook
APP_ENV=production
APP_DEBUG=false
APP_KEY=${APP_KEY}
APP_URL=http://${PUBLIC_IP}

LOG_CHANNEL=stderr
LOG_LEVEL=info

DB_CONNECTION=mysql
DB_HOST=db
DB_PORT=3306
DB_DATABASE=${DB_DATABASE}
DB_USERNAME=${DB_USERNAME}
DB_PASSWORD=${DB_PASSWORD}

SESSION_DRIVER=file
CACHE_STORE=file
QUEUE_CONNECTION=sync
EOF

  chmod 600 "$APP_DIR/backend/.env"
  chown "$DEPLOY_USER:$DEPLOY_USER" "$APP_DIR/backend/.env"
  echo "Created $APP_DIR/backend/.env with generated APP_KEY and APP_URL=http://${PUBLIC_IP}."
else
  echo "$APP_DIR/backend/.env already exists — preserving existing values."
fi

echo ""
echo "=== VM Provisioning Complete ==="
echo "Directory structure ready at $APP_DIR"
ls -la "$APP_DIR"
