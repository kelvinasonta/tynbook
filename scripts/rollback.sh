#!/usr/bin/env bash
set -euo pipefail

TARGET_TAG="${1:-}"
APP_DIR="/opt/tynbook"

if [[ -z "$TARGET_TAG" ]]; then
  echo "Usage: $0 <image-tag>"
  echo "Example: $0 05bfa3a"
  exit 1
fi

cd "$APP_DIR"

CURRENT_TAG=$(grep '^IMAGE_TAG=' .env | cut -d'=' -f2 || echo "unknown")
echo "=== Starting Rollback ==="
echo "Current version : $CURRENT_TAG"
echo "Target version  : $TARGET_TAG"

# Update IMAGE_TAG in .env
if grep -q '^IMAGE_TAG=' .env; then
  sed -i "s/^IMAGE_TAG=.*/IMAGE_TAG=${TARGET_TAG}/" .env
else
  echo "IMAGE_TAG=${TARGET_TAG}" >> .env
fi

# Pull the target immutable images and recreate containers
echo "Pulling images for tag: $TARGET_TAG..."
docker compose pull

echo "Recreating containers..."
docker compose up -d

# Wait briefly for internal Nginx/PHP-FPM readiness
sleep 3

echo "=== Verification ==="
docker ps --format "table {{.Names}}\t{{.Image}}\t{{.Status}}"
echo ""
echo "Live /api/version response:"
curl -s http://localhost/api/version
echo ""
