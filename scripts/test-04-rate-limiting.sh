#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/tokens.env"
source "$SCRIPT_DIR/test_helper.sh"

echo ""
echo -e "${BLUE}╔══════════════════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║  TEST 04: Rate Limiting (Req 4 & 12)                  ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# TEST 4.1: Send 11 rapid requests to external orders API, verify 429
echo -e "${YELLOW}TEST 4.1: Send rapid requests exceeding limit (10 req/min), verify HTTP 429 Too Many Requests${NC}"

HTTP_STATUS="200"
for i in {1..11}; do
  call_api "GET" "$GATEWAY/external/v1/orders" -H "Authorization: Bearer $RATE_LIMIT_TOKEN"
  HTTP_STATUS="$LAST_STATUS"
  if [ "$HTTP_STATUS" = "429" ]; then
    break
  fi
done

assert_status "$HTTP_STATUS" "429" "The 11th request is rate limited and returns 429"

# TEST 4.2: Verify different rate limit for internal API (higher limit, 100/min)
echo ""
echo -e "${YELLOW}TEST 4.2: Verify higher rate limit (100 req/min) for internal API${NC}"

SUCCESS_COUNT=0
for i in {1..15}; do
  call_api "GET" "$GATEWAY/internal/v1/orders" -H "Authorization: Bearer $RATE_LIMIT_INTERNAL_TOKEN"
  if [ "$LAST_STATUS" = "200" ]; then
    SUCCESS_COUNT=$((SUCCESS_COUNT + 1))
  fi
done

echo "  Sent 15 internal requests. Successful: $SUCCESS_COUNT"
if [ "$SUCCESS_COUNT" = "15" ]; then
  pass_test "Internal API permits more than 10 requests rapidly (Internal limit is higher)"
else
  fail_test "Internal API permits more than 10 requests rapidly" "Only $SUCCESS_COUNT of 15 requests succeeded."
fi
