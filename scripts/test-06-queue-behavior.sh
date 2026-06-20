#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/tokens.env"
source "$SCRIPT_DIR/test_helper.sh"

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

echo ""
echo -e "${BLUE}╔══════════════════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║  TEST 06: Queue Behavior (Req 7 & 8)                 ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# TEST 6.1: Submit bulk order request, verify 202 Accepted and QUEUED response
echo -e "${YELLOW}TEST 6.1: POST to /external/v1/bulk-orders, verify HTTP 202 Accepted and QUEUED status${NC}"

BODY='{"orderId": "BULK-001", "product": "Bulk License Pack", "amount": 12000.0}'

call_api "POST" "$GATEWAY/external/v1/bulk-orders" \
  -H "Authorization: Bearer $EXTERNAL_TOKEN" \
  -H "Content-Type: application/json" \
  -d "$BODY"

assert_status "$LAST_STATUS" "202" "Bulk order accepted"
assert_contains "$LAST_BODY" "QUEUED" "Response contains status QUEUED"
assert_contains "$LAST_BODY" "queueId" "Response contains queueId"

# TEST 6.2: Verify queue status via internal queue status API
echo ""
echo -e "${YELLOW}TEST 6.2: Verify queue size and status via internal API /internal/v1/queue/status${NC}"

call_api "GET" "$GATEWAY/internal/v1/queue/status" \
  -H "Authorization: Bearer $INTERNAL_TOKEN"

assert_status "$LAST_STATUS" "200" "Queue status API returns 200"
assert_contains "$LAST_BODY" "queueCapacity" "Queue status contains queueCapacity"

# TEST 6.3: Flood bulk-orders queue beyond capacity (capacity is 5), verify Queue-Full Rejection
echo ""
echo -e "${YELLOW}TEST 6.3: Flood bulk-orders queue with 8 concurrent requests (capacity is 5), verify 503 rejection${NC}"

# Temporary file to store results
RESULTS_FILE=$(mktemp)

send_bulk_request() {
  call_api "POST" "$GATEWAY/external/v1/bulk-orders" \
    -H "Authorization: Bearer $EXTERNAL_TOKEN" \
    -H "Content-Type: application/json" \
    -d "$BODY"
  echo "$LAST_STATUS" >> "$RESULTS_FILE"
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
