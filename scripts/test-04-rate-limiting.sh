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
echo -e "${BLUE}║  TEST 04: Rate Limiting (Req 4 & 12)                  ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# TEST 4.1: Send 11 rapid requests to external orders API, verify 429
echo -e "${YELLOW}TEST 4.1: Send rapid requests exceeding limit (10 req/min), verify HTTP 429 Too Many Requests${NC}"

HTTP_STATUS="200"
for i in {1..11}; do
  RESPONSE=$(curl -s -o /dev/null -w "%{http_code}" \
    -H "Authorization: Bearer $RATE_LIMIT_TOKEN" \
    "$GATEWAY/external/v1/orders")
  HTTP_STATUS="$RESPONSE"
  echo "  Request $i: HTTP $HTTP_STATUS"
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
  RESPONSE=$(curl -s -o /dev/null -w "%{http_code}" \
    -H "Authorization: Bearer $RATE_LIMIT_INTERNAL_TOKEN" \
    "$GATEWAY/internal/v1/orders")
  if [ "$RESPONSE" = "200" ]; then
    SUCCESS_COUNT=$((SUCCESS_COUNT + 1))
  fi
done

echo "  Sent 15 internal requests. Successful: $SUCCESS_COUNT"
if [ "$SUCCESS_COUNT" = "15" ]; then
  pass_test "Internal API permits more than 10 requests rapidly (Internal limit is higher)"
else
  fail_test "Internal API permits more than 10 requests rapidly" "Only $SUCCESS_COUNT of 15 requests succeeded."
fi
