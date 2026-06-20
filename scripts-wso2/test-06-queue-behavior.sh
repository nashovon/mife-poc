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
echo -e "${BLUE}║  TEST 06: Queue Behavior (Req 7 & 8)                 ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# TEST 6.1: Submit bulk order request, verify 202 Accepted and QUEUED response
echo -e "${YELLOW}TEST 6.1: POST to /external/v1/bulk-orders, verify HTTP 202 Accepted and QUEUED status${NC}"

BODY='{"orderId": "BULK-001", "product": "Bulk License Pack", "amount": 12000.0}'

RESPONSE=$(curl -s -w "\n%{http_code}" \
  -H "Authorization: Bearer $EXTERNAL_TOKEN" \
  -H "Content-Type: application/json" \
  -d "$BODY" \
  "$GATEWAY/external/v1/bulk-orders")

HTTP_STATUS=$(echo "$RESPONSE" | tail -n1)
RESPONSE_BODY=$(echo "$RESPONSE" | sed '$d')

assert_status "$HTTP_STATUS" "202" "Bulk order accepted"
assert_contains "$RESPONSE_BODY" "QUEUED" "Response contains status QUEUED"
assert_contains "$RESPONSE_BODY" "queueId" "Response contains queueId"

# TEST 6.2: Verify queue status via internal queue status API
echo ""
echo -e "${YELLOW}TEST 6.2: Verify queue size and status via internal API /internal/v1/queue/status${NC}"

STATUS_RESPONSE=$(curl -s -w "\n%{http_code}" \
  -H "Authorization: Bearer $INTERNAL_TOKEN" \
  "$GATEWAY/internal/v1/queue/status")

HTTP_STATUS_STAT=$(echo "$STATUS_RESPONSE" | tail -n1)
RESPONSE_BODY_STAT=$(echo "$STATUS_RESPONSE" | sed '$d')

assert_status "$HTTP_STATUS_STAT" "200" "Queue status API returns 200"
assert_contains "$RESPONSE_BODY_STAT" "queueCapacity" "Queue status contains queueCapacity"

# TEST 6.3: Flood bulk-orders queue beyond capacity (capacity is 5), verify Queue-Full Rejection
echo ""
echo -e "${YELLOW}TEST 6.3: Flood bulk-orders queue with 8 concurrent requests (capacity is 5), verify 503 rejection${NC}"

# Temporary file to store results
RESULTS_FILE=$(mktemp)

send_bulk_request() {
  local res=$(curl -s -w "%{http_code}" -o /dev/null \
    -H "Authorization: Bearer $EXTERNAL_TOKEN" \
    -H "Content-Type: application/json" \
    -d "$BODY" \
    "$GATEWAY/external/v1/bulk-orders")
  echo "$res" >> "$RESULTS_FILE"
}

# Flood with 8 requests
for i in {1..8}; do
  send_bulk_request &
done

wait

echo "  Statuses received:"
cat "$RESULTS_FILE" | sed 's/^/    - HTTP /'

STATUS_503_COUNT=$(grep -c "503" "$RESULTS_FILE" || echo "0")
STATUS_202_COUNT=$(grep -c "202" "$RESULTS_FILE" || echo "0")

echo "  Summary: $STATUS_202_COUNT queued (202), $STATUS_503_COUNT rejected (503)"

rm -f "$RESULTS_FILE"

if [ "$STATUS_503_COUNT" -gt 0 ]; then
  pass_test "At least one request was rejected with HTTP 503 Service Unavailable (Queue-Full protection DLQ trigger)"
else
  fail_test "At least one request was rejected with HTTP 503 Service Unavailable" "All requests succeeded or failed otherwise."
fi
