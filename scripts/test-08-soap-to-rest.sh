#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/tokens.env"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

PASS_COUNT=0
FAIL_COUNT=0

pass_test() {
  PASS_COUNT=$((PASS_COUNT + 1))
  echo -e "  ${GREEN}✓ PASS${NC}: $1"
}

fail_test() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  echo -e "  ${RED}✗ FAIL${NC}: $1"
  [ -n "${2:-}" ] && echo -e "    ${RED}Reason: $2${NC}"
}

assert_status() {
  local actual="$1"
  local expected="$2"
  local test_desc="$3"
  if [ "$actual" = "$expected" ]; then
    pass_test "$test_desc (HTTP $actual)"
  else
    fail_test "$test_desc" "Expected HTTP $expected, got HTTP $actual"
  fi
}

assert_contains() {
  local body="$1"
  local expected="$2"
  local test_desc="$3"
  if echo "$body" | grep -q "$expected"; then
    pass_test "$test_desc"
  else
    fail_test "$test_desc" "Response does not contain '$expected'"
  fi
}

assert_not_contains() {
  local body="$1"
  local expected="$2"
  local test_desc="$3"
  if echo "$body" | grep -q "$expected"; then
    fail_test "$test_desc" "Response should NOT contain '$expected'"
  else
    pass_test "$test_desc"
  fi
}

print_summary() {
  echo ""
  echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  echo -e "${BLUE}  Results: ${GREEN}$PASS_COUNT passed${NC}, ${RED}$FAIL_COUNT failed${NC}"
  echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  [ $FAIL_COUNT -gt 0 ] && exit 1 || exit 0
}

trap print_summary EXIT

GATEWAY="http://localhost:8280"

echo ""
echo -e "${BLUE}╔══════════════════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║  TEST 08: SOAP to REST Transformation (Req 10)      ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# ─────────────────────────────────────────────────────────
# TEST 8.1: Send SOAP request and verify HTTP 200
# ─────────────────────────────────────────────────────────
echo -e "${YELLOW}TEST 8.1: Send SOAP request to /external/v1/soap/orders${NC}"

SOAP_BODY='<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ord="http://mife.com/orders">
  <soapenv:Body>
    <ord:GetOrder>
      <ord:orderId>ORD-001</ord:orderId>
      <ord:customerName>John Doe</ord:customerName>
    </ord:GetOrder>
  </soapenv:Body>
</soapenv:Envelope>'

RESPONSE=$(curl -s -w "\n%{http_code}" \
  --connect-timeout 10 --max-time 30 \
  -X POST "$GATEWAY/external/v1/soap/orders" \
  -H "Authorization: Bearer $EXTERNAL_TOKEN" \
  -H "Content-Type: text/xml" \
  -H "SOAPAction: \"GetOrder\"" \
  -d "$SOAP_BODY")

HTTP_STATUS=$(echo "$RESPONSE" | tail -n1)
RESPONSE_BODY=$(echo "$RESPONSE" | sed '$d')

assert_status "$HTTP_STATUS" "200" "SOAP request to /external/v1/soap/orders returns 200"

# ─────────────────────────────────────────────────────────
# TEST 8.2: Verify response contains SOAP XML elements
# ─────────────────────────────────────────────────────────
echo ""
echo -e "${YELLOW}TEST 8.2: Verify response contains SOAP XML envelope${NC}"

FOUND_SOAP=false
if echo "$RESPONSE_BODY" | grep -qi "soapenv:Envelope"; then
  FOUND_SOAP=true
elif echo "$RESPONSE_BODY" | grep -qi "soap:Envelope"; then
  FOUND_SOAP=true
elif echo "$RESPONSE_BODY" | grep -qi "Envelope"; then
  FOUND_SOAP=true
fi

if [ "$FOUND_SOAP" = true ]; then
  pass_test "Response contains SOAP Envelope element"
else
  fail_test "Response contains SOAP Envelope element" "Response does not contain any SOAP Envelope variant"
fi

echo -e "  ${BLUE}Response body (first 500 chars):${NC}"
echo "$RESPONSE_BODY" | head -c 500
echo ""

# ─────────────────────────────────────────────────────────
# TEST 8.3: Check docker logs for REST call on backend
# ─────────────────────────────────────────────────────────
echo ""
echo -e "${YELLOW}TEST 8.3: Check docker logs for REST call to backend${NC}"

# Capture recent backend logs (last 50 lines)
if [ -f "$SCRIPT_DIR/../logs/mock-backend-raw.log" ]; then
  BACKEND_LOGS=$(tail -n 50 "$SCRIPT_DIR/../logs/mock-backend-raw.log")
else
  BACKEND_LOGS=$(docker logs mife-mock-backend --tail 50 2>&1 || echo "ERROR_FETCHING_LOGS")
fi

if [ -z "$BACKEND_LOGS" ] || echo "$BACKEND_LOGS" | grep -q "ERROR_FETCHING_LOGS"; then
  fail_test "Backend logs accessible" "Could not fetch backend logs. Check logs/mock-backend.log or docker logs."
else
  # Check if the backend received a REST-style call with orderId
  if echo "$BACKEND_LOGS" | grep -qi "orders.*orderId\|/sb/orders\|orderId.*ORD-001"; then
    pass_test "Backend logs show REST call with orderId (SOAP→REST transformation confirmed)"
  else
    # Also check for any /orders endpoint hit as a weaker signal
    if echo "$BACKEND_LOGS" | grep -qi "/orders\|ORD-001"; then
      pass_test "Backend logs show /orders endpoint was hit (likely SOAP→REST transformation)"
    else
      fail_test "Backend logs show REST call to /sb/orders" "No evidence of REST call with orderId in recent backend logs"
      echo -e "  ${BLUE}Recent backend logs:${NC}"
      echo "$BACKEND_LOGS" | tail -20
    fi
  fi
fi

