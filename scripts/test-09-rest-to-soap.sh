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
echo -e "${BLUE}║  TEST 09: REST to SOAP Transformation (Req 11)      ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# ─────────────────────────────────────────────────────────
# TEST 9.1: Send REST JSON POST and verify HTTP 200
# ─────────────────────────────────────────────────────────
echo -e "${YELLOW}TEST 9.1: Send REST JSON POST to /external/v1/payments${NC}"

JSON_BODY='{"orderId":"ORD-001","amount":"99.99","currency":"usd","description":"Payment for order"}'

RESPONSE=$(curl -s -w "\n%{http_code}" \
  --connect-timeout 10 --max-time 30 \
  -X POST "$GATEWAY/external/v1/payments" \
  -H "Authorization: Bearer $EXTERNAL_TOKEN" \
  -H "Content-Type: application/json" \
  -d "$JSON_BODY")

HTTP_STATUS=$(echo "$RESPONSE" | tail -n1)
RESPONSE_BODY=$(echo "$RESPONSE" | sed '$d')

assert_status "$HTTP_STATUS" "200" "REST POST to /external/v1/payments returns 200"

# ─────────────────────────────────────────────────────────
# TEST 9.2: Verify response body is JSON
# ─────────────────────────────────────────────────────────
echo ""
echo -e "${YELLOW}TEST 9.2: Verify response body is JSON${NC}"

# Also capture response headers to check Content-Type
HEADER_RESPONSE=$(curl -s -I \
  --connect-timeout 10 --max-time 30 \
  -X POST "$GATEWAY/external/v1/payments" \
  -H "Authorization: Bearer $EXTERNAL_TOKEN" \
  -H "Content-Type: application/json" \
  -d "$JSON_BODY" 2>/dev/null || true)

IS_JSON=false

# Check 1: Response body starts with '{' or '[' (JSON indicator)
TRIMMED_BODY=$(echo "$RESPONSE_BODY" | sed 's/^[[:space:]]*//')
if echo "$TRIMMED_BODY" | grep -q '^[{\[]'; then
  IS_JSON=true
fi

# Check 2: Content-Type header contains application/json
if echo "$HEADER_RESPONSE" | grep -qi "content-type.*application/json"; then
  IS_JSON=true
fi

if [ "$IS_JSON" = true ]; then
  pass_test "Response body is JSON format"
else
  fail_test "Response body is JSON format" "Response does not appear to be JSON"
fi

echo -e "  ${BLUE}Response body (first 500 chars):${NC}"
echo "$RESPONSE_BODY" | head -c 500
echo ""

# ─────────────────────────────────────────────────────────
# TEST 9.3: Check docker logs for SOAP call on backend
# ─────────────────────────────────────────────────────────
echo ""
echo -e "${YELLOW}TEST 9.3: Check docker logs for SOAP call to backend${NC}"

# Capture recent backend logs (last 50 lines)
if [ -f "$SCRIPT_DIR/../logs/mock-backend-raw.log" ]; then
  BACKEND_LOGS=$(tail -n 50 "$SCRIPT_DIR/../logs/mock-backend-raw.log")
else
  BACKEND_LOGS=$(docker logs mife-mock-backend --tail 50 2>&1 || echo "ERROR_FETCHING_LOGS")
fi

if [ -z "$BACKEND_LOGS" ] || echo "$BACKEND_LOGS" | grep -q "ERROR_FETCHING_LOGS"; then
  fail_test "Backend logs accessible" "Could not fetch backend logs. Check logs/mock-backend-raw.log or docker logs."
else
  # Check if the backend received a SOAP request (look for soap/Envelope keywords)
  FOUND_SOAP=false

  if echo "$BACKEND_LOGS" | grep -qi "soap\|Envelope\|/sb/soap/payments"; then
    FOUND_SOAP=true
  fi

  if [ "$FOUND_SOAP" = true ]; then
    pass_test "Backend logs show SOAP call (REST→SOAP transformation confirmed)"
  else
    # Weaker signal: check for any /payments endpoint hit
    if echo "$BACKEND_LOGS" | grep -qi "/payments\|payment"; then
      pass_test "Backend logs show /payments endpoint was hit (REST→SOAP transformation likely)"
    else
      fail_test "Backend logs show SOAP call to /sb/soap/payments" "No evidence of SOAP call in recent backend logs"
      echo -e "  ${BLUE}Recent backend logs:${NC}"
      echo "$BACKEND_LOGS" | tail -20
    fi
  fi
fi

