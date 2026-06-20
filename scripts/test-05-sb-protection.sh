#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/tokens.env"
source "$SCRIPT_DIR/test_helper.sh"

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
  call_api "GET" "$GATEWAY/external/v1/orders" -H "Authorization: Bearer $EXTERNAL_TOKEN"
  echo "$LAST_STATUS" >> "$RESULTS_FILE"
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
  fail_test "At least one request was rejected with HTTP 503 Service Unavailable" "All requests succeeded or failed otherwise. Check gateway concurrency logs."
fi
