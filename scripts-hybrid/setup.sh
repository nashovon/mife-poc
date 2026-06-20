#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

echo "=== MIFE POC Setup (Hybrid APIM + Kong Mode) ==="

# 1. Create logs directory & clean old logs
mkdir -p "$PROJECT_ROOT/logs"
pkill -f "docker logs -f mife-mock-backend" || true
rm -f "$PROJECT_ROOT/logs/mock-backend.log"
touch "$PROJECT_ROOT/logs/mock-backend.log"

# 2. Build Mock Southbound Backend
echo "Building Mock Southbound Backend..."
cd "$PROJECT_ROOT/mock-backend"
mvn clean package -DskipTests -q
cd "$SCRIPT_DIR"

# 3. Spin up hybrid docker-compose
echo "Starting Hybrid Docker Compose services (APIM + Kong + Mock Backend)..."
cd "$PROJECT_ROOT"
docker-compose -f docker-compose-hybrid.yml down -v || true
docker-compose -f docker-compose-hybrid.yml up -d --build
cd "$SCRIPT_DIR"

# 4. Wait for all services to become healthy
echo "Waiting for services to start..."
MAX_ATTEMPTS=45
attempt=1
backend_ready=false
apim_ready=false
kong_ready=false

while [ $attempt -le $MAX_ATTEMPTS ]; do
    if ! $backend_ready; then
        if curl -s -f http://localhost:8080/actuator/health > /dev/null; then
            echo "  ✓ Mock Southbound Backend is ready!"
            backend_ready=true
        fi
    fi

    if ! $apim_ready; then
        # WSO2 APIM management UI health check
        if curl -k -s -f https://localhost:9443/carbon/admin/login.jsp > /dev/null; then
            echo "  ✓ WSO2 APIM Management Plane is ready!"
            apim_ready=true
        fi
    fi

    if ! $kong_ready; then
        # Kong health check
        if curl -s http://localhost:8280/external/v1/orders -H "Authorization: Bearer test" 2>&1 | grep -q "INVALID_TOKEN"; then
            echo "  ✓ Kong Gateway is ready!"
            kong_ready=true
        fi
    fi

    if $backend_ready && $apim_ready && $kong_ready; then
        break
    fi

    echo "  ... waiting ($attempt/$MAX_ATTEMPTS) ..."
    sleep 4
    attempt=$((attempt + 1))
done

if [ "$backend_ready" = false ] || [ "$apim_ready" = false ] || [ "$kong_ready" = false ]; then
    echo "ERROR: Services failed to start within timeout."
    exit 1
fi

# 5. Tail mock backend logs to logs/mock-backend.log
echo "Starting Mock Backend log forwarder..."
nohup docker logs -f mife-mock-backend > "$PROJECT_ROOT/logs/mock-backend.log" 2>&1 &

# 6. Call WSO2 APIM RemoteUserStoreManagerService SOAP API to register client usernames
echo "Registering Users in WSO2 APIM via SOAP..."
register_soap_user() {
    local username="$1"
    curl -k -s -X POST https://localhost:9443/services/RemoteUserStoreManagerService \
      -u admin:admin \
      -H "Content-Type: text/xml" \
      -H "SOAPAction: urn:addUser" \
      -d "<soapenv:Envelope xmlns:soapenv=\"http://schemas.xmlsoap.org/soap/envelope/\" xmlns:service=\"http://service.ws.um.carbon.wso2.org\">
        <soapenv:Header/>
        <soapenv:Body>
          <service:addUser>
            <service:userName>${username}</service:userName>
            <service:credential>Password123!</service:credential>
            <service:profileName>default</service:profileName>
            <service:requirePasswordChange>false</service:requirePasswordChange>
          </service:addUser>
        </soapenv:Body>
      </soapenv:Envelope>" > /dev/null || true
}

register_soap_user "external-client"
register_soap_user "internal-client"
register_soap_user "limited-client"
register_soap_user "no-scope-client"
register_soap_user "rate-limit-client"
register_soap_user "rate-limit-internal-client"
echo "  ✓ Users registered."

# 7. Call WSO2 APIM DCR API to register the test application
echo "Registering test application via WSO2 DCR..."
CLIENT_NAME="MIFE-Test-App-$(date +%s)"
DCR_RESPONSE=$(curl -k -s -X POST https://localhost:9443/client-registration/v0.17/register \
  -u admin:admin \
  -H "Content-Type: application/json" \
  -d "{
    \"clientName\": \"$CLIENT_NAME\",
    \"owner\": \"admin\",
    \"grantType\": \"password client_credentials\",
    \"saasApp\": true,
    \"tokenType\": \"JWT\"
  }")

CLIENT_ID=$(echo "$DCR_RESPONSE" | grep -oE '"clientId":"[^"]*' | cut -d'"' -f4)
CLIENT_SECRET=$(echo "$DCR_RESPONSE" | grep -oE '"clientSecret":"[^"]*' | cut -d'"' -f4)

if [ -z "$CLIENT_ID" ] || [ -z "$CLIENT_SECRET" ]; then
    echo "ERROR: Failed to register DCR application. Response: $DCR_RESPONSE"
    exit 1
fi
echo "  ✓ Application registered (Client ID: $CLIENT_ID)"

# 8. Request access tokens for all required scope combinations
echo "Requesting OAuth2 JWT access tokens..."
get_token() {
    local username="$1"
    local scope="$2"
    local response
    response=$(curl -k -s -X POST https://localhost:9443/oauth2/token \
      -u "${CLIENT_ID}:${CLIENT_SECRET}" \
      -d "grant_type=password&username=${username}&password=Password123!&scope=${scope}")
    echo "$response" | grep -o '"access_token":"[^"]*' | cut -d'"' -f4
}

EXTERNAL_TOKEN=$(get_token "external-client" "orders:read orders:write customers:read payments:write")
INTERNAL_TOKEN=$(get_token "internal-client" "internal:orders:read internal:customers:read internal:admin")
LIMITED_TOKEN=$(get_token "limited-client" "orders:read")
NO_SCOPE_TOKEN=$(get_token "no-scope-client" "")
RATE_LIMIT_TOKEN=$(get_token "rate-limit-client" "orders:read")
RATE_LIMIT_INTERNAL_TOKEN=$(get_token "rate-limit-internal-client" "internal:orders:read")

# 9. Output to scripts-hybrid/tokens.env
cat << EOF > "$SCRIPT_DIR/tokens.env"
# Test tokens for MIFE POC - Hybrid Mode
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
echo "Tokens saved to scripts-hybrid/tokens.env"
echo "Run ./test-all.sh to execute all tests"
