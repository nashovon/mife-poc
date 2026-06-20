#!/bin/bash
# ──────────────────────────────────────────────────────────
# MIFE POC — Cleanup & Shutdown Script
# ──────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

echo -e "${BLUE}=== MIFE POC Shutdown & Cleanup ===${NC}"

# 1. Stop background log forwarders
echo "Stopping background log forwarders..."
pkill -f "docker logs -f mife-mock-backend" || true

# 2. Stop Docker Compose services and remove volumes
echo "Stopping Docker containers and removing database volumes..."
cd "$PROJECT_ROOT"
if command -v /opt/homebrew/bin/docker-compose &> /dev/null; then
  /opt/homebrew/bin/docker-compose down -v
else
  docker-compose down -v
fi

echo ""
echo -e "${GREEN}✓ All services stopped and volumes cleaned up successfully!${NC}"
