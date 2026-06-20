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
echo -e "${BLUE}║  TEST 02: Header Alignment (Req 2)                   ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# TEST 2.1: Send Request with Correlation Tracking headers
echo -e "${YELLOW}TEST 2.1: Send custom correlation and tracking headers, verify SB receives them mapped${NC}"
> "$SCRIPT_DIR/../logs/mock-backend.log"

CORR_ID="test-correlation-12345"
REQ_ID="test-request-67890"

RESPONSE=$(curl -s -w "\n%{http_code}" \
  -H "Authorization: Bearer $EXTERNAL_TOKEN" \
  -H "X-Correlation-ID: $CORR_ID" \
  -H "X-Request-ID: $REQ_ID" \
  -H "X-Client-Name: MyClientApp" \
  -H "Cookie: session_id=abc123xyz" \
  "$GATEWAY/external/v1/orders")

HTTP_STATUS=$(echo "$RESPONSE" | tail -n1)
assert_status "$HTTP_STATUS" "200" "Forwarded successfully"

sleep 0.5
BACKEND_LOGS=$(tail -n 30 "$SCRIPT_DIR/../logs/mock-backend.log")

# Check header mapping
if echo "$BACKEND_LOGS" | grep -qi "X-Correlation-ID: $CORR_ID"; then
  pass_test "Correlation ID preserved: $CORR_ID"
else
  fail_test "Correlation ID preserved" "X-Correlation-ID not matched in backend log"
fi

if echo "$BACKEND_LOGS" | grep -qi "X-SB-Request-Id: $REQ_ID"; then
  pass_test "Request ID mapped to X-SB-Request-Id: $REQ_ID"
else
  fail_test "Request ID mapped to X-SB-Request-Id" "X-SB-Request-Id not matched in backend log"
fi

if echo "$BACKEND_LOGS" | grep -qi "X-SB-Source-System: MyClientApp"; then
  pass_test "Client Name mapped to X-SB-Source-System: MyClientApp"
else
  fail_test "Client Name mapped to X-SB-Source-System" "X-SB-Source-System not matched in backend log"
fi

# Check added required SB headers
if echo "$BACKEND_LOGS" | grep -qi "X-SB-Timestamp:"; then
  pass_test "Required header X-SB-Timestamp added"
else
  fail_test "Required header X-SB-Timestamp added"
fi

if echo "$BACKEND_LOGS" | grep -qi "X-SB-Gateway:"; then
  pass_test "Required header X-SB-Gateway added"
else
  fail_test "Required header X-SB-Gateway added"
fi

# Check removed headers
if echo "$BACKEND_LOGS" | grep -qi "Cookie:"; then
  fail_test "Cookie header removed" "Cookie header was forwarded to SB!"
else
  pass_test "Cookie header removed"
fi

# TEST 2.2: Send request without Correlation ID, verify one is generated
echo ""
echo -e "${YELLOW}TEST 2.2: Send request without correlation ID, verify automatic generation${NC}"
> "$SCRIPT_DIR/../logs/mock-backend.log"

RESPONSE_GEN=$(curl -s -w "\n%{http_code}" \
  -H "Authorization: Bearer $EXTERNAL_TOKEN" \
  "$GATEWAY/external/v1/orders")

HTTP_STATUS_GEN=$(echo "$RESPONSE_GEN" | tail -n1)
assert_status "$HTTP_STATUS_GEN" "200" "Request succeeded"

sleep 0.5
BACKEND_LOGS_GEN=$(tail -n 30 "$SCRIPT_DIR/../logs/mock-backend.log")

if echo "$BACKEND_LOGS_GEN" | grep -qi "X-Correlation-ID: "; then
  GEN_ID=$(echo "$BACKEND_LOGS_GEN" | grep -i "X-Correlation-ID:" | awk '{print $2}' | tr -d '\r')
  pass_test "Correlation ID generated: $GEN_ID"
else
  fail_test "Correlation ID generated" "No X-Correlation-ID found in backend log"
fi
