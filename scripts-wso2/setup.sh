#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$SCRIPT_DIR"

# Enforce Java 17 for local JVM services
if command -v /usr/libexec/java_home &> /dev/null; then
    export JAVA_HOME="$(/usr/libexec/java_home -v 17)"
    export PATH="$JAVA_HOME/bin:$PATH"
fi

echo "=== MIFE POC Setup (Local JVM Mode) ==="

# 1. Create logs directory
mkdir -p "$PROJECT_ROOT/logs"
rm -f "$PROJECT_ROOT/logs/mock-backend.log"
touch "$PROJECT_ROOT/logs/mock-backend.log"

# 2. Kill any previously running instances
echo "Stopping any existing gateway or mock-backend instances..."
pkill -f mife-gateway || true
pkill -f mock-backend || true
sleep 1

# 3. Build project if targets don't exist
if [ ! -f "$PROJECT_ROOT/mock-backend/target/mock-backend-1.0.0.jar" ] || [ ! -f "$PROJECT_ROOT/mife-gateway/target/mife-gateway-1.0.0.jar" ]; then
    echo "Building packages..."
    cd "$PROJECT_ROOT"
    /opt/homebrew/bin/mvn clean package -DskipTests
    cd "$SCRIPT_DIR"
fi

# 4. Start Mock Southbound Backend
echo "Starting Mock Southbound Backend on port 8080..."
nohup java -jar "$PROJECT_ROOT/mock-backend/target/mock-backend-1.0.0.jar" >> "$PROJECT_ROOT/logs/mock-backend.log" 2>&1 &

# 5. Start MIFE API Gateway (simulating WSO2)
echo "Starting MIFE API Gateway on port 8280..."
nohup java -jar "$PROJECT_ROOT/mife-gateway/target/mife-gateway-1.0.0.jar" > "$PROJECT_ROOT/logs/mife-gateway-raw.log" 2>&1 &

# 6. Wait for services to become healthy
echo "Waiting for services to start..."
MAX_ATTEMPTS=30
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
        if curl -s -f http://localhost:8280/actuator/health > /dev/null; then
            echo "  ✓ MIFE API Gateway is ready!"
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
    exit 1
fi

# 7. Generate Test OAuth/JWT Tokens (Requirement 9 & 12)
echo "Generating test JWT tokens..."

# Helper function to request token from gateway auth endpoint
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
