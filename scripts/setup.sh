#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

echo "=== MIFE POC Setup (Kong API Gateway in Docker Mode) ==="

# 1. Create logs directory
mkdir -p "$PROJECT_ROOT/logs"

# 2. Stop and clean up any existing containers and host processes
echo "Stopping any existing local services..."
pkill -f mife-gateway || true
pkill -f mock-backend || true
pkill -f "docker logs -f mife-mock-backend" || true

if command -v /opt/homebrew/bin/docker-compose &> /dev/null; then
  DOCKER_COMPOSE="/opt/homebrew/bin/docker-compose"
else
  DOCKER_COMPOSE="docker-compose"
fi

echo "Cleaning up docker containers..."
$DOCKER_COMPOSE down -v || true

# 3. Build mock-backend JAR
echo "Building mock-backend package..."
cd "$PROJECT_ROOT"
/opt/homebrew/bin/mvn clean package -pl mock-backend -am -DskipTests
cd "$SCRIPT_DIR"

# 4. Start Docker Compose services
echo "Starting Kong and Mock Southbound Backend via Docker Compose..."
$DOCKER_COMPOSE up -d --build

# 5. Wait for services to become healthy
echo "Waiting for services to start..."
MAX_ATTEMPTS=45
attempt=1
backend_ready=false
gateway_ready=false

while [ $attempt -le $MAX_ATTEMPTS ]; do
    if ! $backend_ready; then
        if curl -s -f http://localhost:8080/actuator/health > /dev/null; then
            echo "  ✓ Mock Southbound Backend is ready!"
            backend_ready=true
        fi
    fi

    if ! $gateway_ready; then
        if curl -s -f http://localhost:8280/auth/token -d '{"clientName":"test"}' -H "Content-Type: application/json" 2>&1 | grep -q "Missing clientName" || curl -s -f http://localhost:8280/auth/token -d '{"clientName":"test"}' -H "Content-Type: application/json" 2>&1 | grep -q "access_token" || curl -s -f http://localhost:8280/auth/token 2>&1 | grep -q "Missing clientName"; then
            echo "  ✓ Kong Gateway is ready!"
            gateway_ready=true
        fi
    fi

    if $backend_ready && $gateway_ready; then
        break
    fi

    sleep 1
    attempt=$((attempt + 1))
done

if [ "$backend_ready" = false ] || [ "$gateway_ready" = false ]; then
    echo "ERROR: Services failed to start within timeout."
    echo "=== Kong logs ==="
    $DOCKER_COMPOSE logs kong || true
    echo "=== Mock Backend logs ==="
    $DOCKER_COMPOSE logs mock-backend || true
    exit 1
fi

# 6. Start log forwarding for test compatibility
echo "Starting log forwarding for mock-backend..."
rm -f "$PROJECT_ROOT/logs/mock-backend-raw.log"
touch "$PROJECT_ROOT/logs/mock-backend-raw.log"

(docker logs -f mife-mock-backend 2>&1 | while read -r line; do
  echo "$line" >> "$PROJECT_ROOT/logs/mock-backend-raw.log"
done) &

# 7. Generate Test OAuth/JWT Tokens (Requirement 9 & 12)
echo "Generating test JWT tokens..."

get_token() {
    local client="$1"
    local scope="$2"
    curl -s -X POST http://localhost:8280/auth/token \
      -H "Content-Type: application/json" \
      -d "{\"clientName\": \"$client\", \"scope\": \"$scope\"}" \
      | grep -o '"access_token":"[^"]*' | grep -o '[^"]*$'
}

EXTERNAL_TOKEN=$(get_token "external-client" "orders:read orders:write customers:read payments:write")
INTERNAL_TOKEN=$(get_token "internal-client" "internal:orders:read internal:customers:read internal:admin")
LIMITED_TOKEN=$(get_token "limited-client" "orders:read")
NO_SCOPE_TOKEN=$(get_token "no-scope-client" "")
RATE_LIMIT_TOKEN=$(get_token "rate-limit-client" "orders:read")
RATE_LIMIT_INTERNAL_TOKEN=$(get_token "rate-limit-internal-client" "internal:orders:read")

# Save to tokens.env
cat << EOF > "$SCRIPT_DIR/tokens.env"
# Test tokens for MIFE POC
EXTERNAL_TOKEN="$EXTERNAL_TOKEN"
INTERNAL_TOKEN="$INTERNAL_TOKEN"
LIMITED_TOKEN="$LIMITED_TOKEN"
NO_SCOPE_TOKEN="$NO_SCOPE_TOKEN"
RATE_LIMIT_TOKEN="$RATE_LIMIT_TOKEN"
RATE_LIMIT_INTERNAL_TOKEN="$RATE_LIMIT_INTERNAL_TOKEN"
INVALID_TOKEN="eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiJleHRlcm5hbC1jbGllbnQiLCJzY29wZSI6Im9yZGVyczpyZWFkIn0.invalid-signature"
EOF

chmod +x "$SCRIPT_DIR/tokens.env"

echo "=== Setup Complete ==="
echo "Tokens saved to scripts/tokens.env"
