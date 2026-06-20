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
echo -e "${BLUE}║  TEST 03: Parameter Alignment (Req 3)                ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# TEST 3.1: Query parameter rewrite to Path (orderId query param)
echo -e "${YELLOW}TEST 3.1: Send query parameter orderId, verify path rewrite to /orders/{id}${NC}"
> "$SCRIPT_DIR/../logs/mock-backend.log"

RESPONSE_PATH=$(curl -s -w "\n%{http_code}" \
  -H "Authorization: Bearer $EXTERNAL_TOKEN" \
  "$GATEWAY/external/v1/orders?orderId=ORD-002")

HTTP_STATUS_PATH=$(echo "$RESPONSE_PATH" | tail -n1)
RESPONSE_BODY_PATH=$(echo "$RESPONSE_PATH" | sed '$d')

assert_status "$HTTP_STATUS_PATH" "200" "Request with orderId query parameter returns 200"
assert_contains "$RESPONSE_BODY_PATH" "ORD-002" "Response contains ORD-002 details"

# Verify mock backend logs to confirm path parameter mapping
sleep 0.5
BACKEND_LOGS=$(tail -n 30 "$SCRIPT_DIR/../logs/mock-backend.log")

if echo "$BACKEND_LOGS" | grep -q "GET /sb/orders/ORD-002"; then
  pass_test "Mock backend received request on rewritten path: /sb/orders/ORD-002"
else
  fail_test "Mock backend received request on rewritten path" "Path rewrite logs not matched in backend log"
fi

# TEST 3.2: Query parameter value transformation (status mapping)
echo ""
echo -e "${YELLOW}TEST 3.2: Send query parameter status=active, verify mapping to status=ACTIVE${NC}"
> "$SCRIPT_DIR/../logs/mock-backend.log"

RESPONSE_VAL=$(curl -s -w "\n%{http_code}" \
  -H "Authorization: Bearer $EXTERNAL_TOKEN" \
  "$GATEWAY/external/v1/orders?status=active")

HTTP_STATUS_VAL=$(echo "$RESPONSE_VAL" | tail -n1)
assert_status "$HTTP_STATUS_VAL" "200" "Status filter request returns 200"

sleep 0.5
BACKEND_LOGS_VAL=$(tail -n 30 "$SCRIPT_DIR/../logs/mock-backend.log")

if echo "$BACKEND_LOGS_VAL" | grep -q "status=ACTIVE"; then
  pass_test "Status 'active' mapped to SB value 'ACTIVE'"
else
  fail_test "Status 'active' mapped to SB value 'ACTIVE'" "Mapped query status not found in backend log"
fi

# TEST 3.3: Default parameter values mapping (limit/offset defaults)
echo ""
echo -e "${YELLOW}TEST 3.3: Send request without limit/offset, verify defaults mapping (pageSize=20, pageStart=0)${NC}"
if echo "$BACKEND_LOGS_VAL" | grep -q "pageSize=20" && echo "$BACKEND_LOGS_VAL" | grep -q "pageStart=0"; then
  pass_test "Missing limit/offset query parameters mapped to defaults: pageSize=20, pageStart=0"
else
  fail_test "Missing limit/offset query parameters mapped to defaults" "Defaults pageSize/pageStart not found in backend log"
fi

# TEST 3.4: Parameter mapping for customers: include_details=true -> detailLevel=FULL
echo ""
echo -e "${YELLOW}TEST 3.4: Call customers with include_details=true, verify mapping to detailLevel=FULL${NC}"
> "$SCRIPT_DIR/../logs/mock-backend.log"

RESPONSE_CUST=$(curl -s -w "\n%{http_code}" \
  -H "Authorization: Bearer $EXTERNAL_TOKEN" \
  "$GATEWAY/external/v1/customers/CUST-001?include_details=true")

HTTP_STATUS_CUST=$(echo "$RESPONSE_CUST" | tail -n1)
assert_status "$HTTP_STATUS_CUST" "200" "Customers API returns 200"

sleep 0.5
BACKEND_LOGS_CUST=$(tail -n 30 "$SCRIPT_DIR/../logs/mock-backend.log")

if echo "$BACKEND_LOGS_CUST" | grep -q "detailLevel=FULL"; then
  pass_test "include_details=true query parameter mapped to detailLevel=FULL"
else
  fail_test "include_details=true query parameter mapped to detailLevel=FULL" "detailLevel=FULL not found in backend log"
fi
