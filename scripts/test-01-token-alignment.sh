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
echo -e "${BLUE}║  TEST 01: Token Alignment (Req 1)                    ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# Clear mock backend log for testing
> "$SCRIPT_DIR/../logs/mock-backend.log"

# TEST 1.1: Valid token alignment
echo -e "${YELLOW}TEST 1.1: Send valid NB token, check SB token generation${NC}"
RESPONSE=$(curl -s -w "\n%{http_code}" -H "Authorization: Bearer $EXTERNAL_TOKEN" "$GATEWAY/external/v1/orders")
HTTP_STATUS=$(echo "$RESPONSE" | tail -n1)
assert_status "$HTTP_STATUS" "200" "Valid NB token returns 200"

# Check mock backend logs for token alignment headers
sleep 0.5
BACKEND_LOGS=$(tail -n 30 "$SCRIPT_DIR/../logs/mock-backend.log" 2>/dev/null || echo "")

if echo "$BACKEND_LOGS" | grep -q "X-SB-Auth-Token"; then
  pass_test "SB received X-SB-Auth-Token header"
else
  fail_test "SB received X-SB-Auth-Token header" "X-SB-Auth-Token not found in backend log"
fi

if echo "$BACKEND_LOGS" | grep -q "X-SB-Client-Id: external-client"; then
  pass_test "SB received correct X-SB-Client-Id: external-client"
else
  fail_test "SB received correct X-SB-Client-Id: external-client" "Client identity not found in backend log"
fi

# TEST 1.2: NB token not blindly forwarded
echo ""
echo -e "${YELLOW}TEST 1.2: Verify NB Authorization token is NOT forwarded to SB${NC}"
if echo "$BACKEND_LOGS" | grep -i "Authorization" | grep -q "$EXTERNAL_TOKEN"; then
  fail_test "NB JWT token is NOT forwarded to SB" "NB Token was found in backend log!"
else
  pass_test "NB JWT token is NOT forwarded to SB"
fi

# TEST 1.3: Invalid token rejected
echo ""
echo -e "${YELLOW}TEST 1.3: Send invalid NB token, verify rejection${NC}"
RESPONSE_ERR=$(curl -s -w "\n%{http_code}" -H "Authorization: Bearer $INVALID_TOKEN" "$GATEWAY/external/v1/orders")
HTTP_STATUS_ERR=$(echo "$RESPONSE_ERR" | tail -n1)
RESPONSE_BODY_ERR=$(echo "$RESPONSE_ERR" | sed '$d')
assert_status "$HTTP_STATUS_ERR" "401" "Invalid token rejected with 401"
if echo "$RESPONSE_BODY_ERR" | grep -q "INVALID_TOKEN"; then
  pass_test "Error response contains INVALID_TOKEN code"
else
  fail_test "Error response contains INVALID_TOKEN code" "Got body: $RESPONSE_BODY_ERR"
fi

# TEST 1.4: Missing token rejected
echo ""
echo -e "${YELLOW}TEST 1.4: Send request without token, verify rejection${NC}"
RESPONSE_MISSING=$(curl -s -w "\n%{http_code}" "$GATEWAY/external/v1/orders")
HTTP_STATUS_MISSING=$(echo "$RESPONSE_MISSING" | tail -n1)
assert_status "$HTTP_STATUS_MISSING" "401" "Missing token rejected with 401"
