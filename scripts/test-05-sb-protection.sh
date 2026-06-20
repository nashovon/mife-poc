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
echo -e "${BLUE}║  TEST 05: Southbound-side Protection - Reject (Req 5&6)║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# TEST 5.1: Send multiple concurrent requests to external orders API, verify some are rejected with 503
# The Gateway external orders API concurrency limit is set to 3.
# We will launch 6 concurrent requests in the background and check response statuses.
echo -e "${YELLOW}TEST 5.1: Launch 6 concurrent requests (limit is 3), verify reject/discard behavior (HTTP 503)${NC}"

# Temporary file to store results
RESULTS_FILE=$(mktemp)

send_request() {
  # Add a tiny initial sleep to let them pile up slightly
  sleep 0.1
  # Make request. The mock backend has a tiny delay or we just run them concurrently to hit the gateway semaphore limit.
  # Since the gateway semaphore is checked in the filter, sending them concurrently will trigger the limit immediately.
  local res=$(curl -s -w "%{http_code}" -o /dev/null \
    -H "Authorization: Bearer $EXTERNAL_TOKEN" \
    "$GATEWAY/external/v1/orders")
  echo "$res" >> "$RESULTS_FILE"
}

# Run 6 requests in the background
for i in {1..6}; do
  send_request &
done

# Wait for all background requests to finish
wait

echo "  Statuses received:"
cat "$RESULTS_FILE" | sed 's/^/    - HTTP /'

STATUS_503_COUNT=$(grep -c "503" "$RESULTS_FILE" || echo "0")
STATUS_200_COUNT=$(grep -c "200" "$RESULTS_FILE" || echo "0")

echo "  Summary: $STATUS_200_COUNT succeeded (200), $STATUS_503_COUNT rejected (503)"

rm -f "$RESULTS_FILE"

if [ "$STATUS_503_COUNT" -gt 0 ]; then
  pass_test "At least one request was rejected with HTTP 503 Service Unavailable (Reject/Discard protection)"
else
  # If we hit rate limits or if it didn't trigger, double check.
  # Since it's local in-memory, if they ran too fast in sequence rather than parallel, it might not hit.
  # Let's verify we got some 503s.
  fail_test "At least one request was rejected with HTTP 503 Service Unavailable" "All requests succeeded or failed otherwise. Check gateway concurrency logs."
fi
