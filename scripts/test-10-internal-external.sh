#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/tokens.env"
source "$SCRIPT_DIR/test_helper.sh"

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

echo ""
echo -e "${BLUE}╔══════════════════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║  TEST 10: Internal/External API Separation (Req 12) ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# ─────────────────────────────────────────────────────────
# TEST 10.1: External API should NOT contain internal fields
# ─────────────────────────────────────────────────────────
echo -e "${YELLOW}TEST 10.1: External API - verify internal fields are stripped${NC}"

call_api "GET" "$GATEWAY/external/v1/orders" \
  -H "Authorization: Bearer $EXTERNAL_TOKEN"

assert_status "$LAST_STATUS" "200" "GET /external/v1/orders with EXTERNAL_TOKEN"

assert_not_contains "$LAST_BODY" "internalNotes" "External response does NOT contain 'internalNotes'"
assert_not_contains "$LAST_BODY" "costPrice" "External response does NOT contain 'costPrice'"
assert_not_contains "$LAST_BODY" "supplierCode" "External response does NOT contain 'supplierCode'"

echo -e "  ${BLUE}External response body (first 500 chars):${NC}"
echo "$LAST_BODY" | head -c 500
echo ""

# ─────────────────────────────────────────────────────────
# TEST 10.2: Internal API SHOULD contain internal fields
# ─────────────────────────────────────────────────────────
echo ""
echo -e "${YELLOW}TEST 10.2: Internal API - verify internal fields are present${NC}"

call_api "GET" "$GATEWAY/internal/v1/orders" \
  -H "Authorization: Bearer $INTERNAL_TOKEN"

assert_status "$LAST_STATUS" "200" "GET /internal/v1/orders with INTERNAL_TOKEN"

# Check if at least one internal field is present
FOUND_INTERNAL_FIELD=false
if echo "$LAST_BODY" | grep -q "internalNotes"; then
  FOUND_INTERNAL_FIELD=true
  pass_test "Internal response contains 'internalNotes'"
fi
if echo "$LAST_BODY" | grep -q "costPrice"; then
  FOUND_INTERNAL_FIELD=true
  pass_test "Internal response contains 'costPrice'"
fi
if echo "$LAST_BODY" | grep -q "supplierCode"; then
  FOUND_INTERNAL_FIELD=true
  pass_test "Internal response contains 'supplierCode'"
fi

if [ "$FOUND_INTERNAL_FIELD" = false ]; then
  fail_test "Internal response contains internal fields" "None of 'internalNotes', 'costPrice', 'supplierCode' found in response"
fi

echo -e "  ${BLUE}Internal response body (first 500 chars):${NC}"
echo "$LAST_BODY" | head -c 500
echo ""

# ─────────────────────────────────────────────────────────
# TEST 10.3: Different rate limits - External (10/min) vs Internal (100/min)
# ─────────────────────────────────────────────────────────
echo ""
echo -e "${YELLOW}TEST 10.3: Rate limit difference - External (10/min) vs Internal (100/min)${NC}"
echo -e "  ${BLUE}NOTE: This test may conflict with earlier rate limit tests if run in the same minute.${NC}"
echo -e "  ${BLUE}      For reliable results, wait 60 seconds after other rate limit tests.${NC}"
echo ""

# --- External rate limit: send 11 requests, expect 429 on or before the 11th ---
echo -e "  ${BLUE}Sending 11 requests to external /external/v1/orders...${NC}"
EXTERNAL_GOT_429=false
EXTERNAL_LAST_STATUS=""

for i in $(seq 1 11); do
  call_api "GET" "$GATEWAY/external/v1/orders" -H "Authorization: Bearer $RATE_LIMIT_TOKEN"
  EXTERNAL_LAST_STATUS="$LAST_STATUS"
  if [ "$LAST_STATUS" = "429" ]; then
    EXTERNAL_GOT_429=true
    break
  fi
done

if [ "$EXTERNAL_GOT_429" = true ]; then
  pass_test "External API rate limited at 10/min (got HTTP 429)"
else
  fail_test "External API rate limited at 10/min" "Sent 11 requests but never got HTTP 429 (last status: $EXTERNAL_LAST_STATUS)"
fi

# --- Internal rate limit: send 11 requests, expect all 200 ---
echo ""
echo -e "  ${BLUE}Sending 11 requests to internal /internal/v1/orders...${NC}"
INTERNAL_ALL_200=true
INTERNAL_FAIL_STATUS=""

for i in $(seq 1 11); do
  call_api "GET" "$GATEWAY/internal/v1/orders" -H "Authorization: Bearer $RATE_LIMIT_INTERNAL_TOKEN"
  if [ "$LAST_STATUS" != "200" ]; then
    INTERNAL_ALL_200=false
    INTERNAL_FAIL_STATUS="$LAST_STATUS"
  fi
done

if [ "$INTERNAL_ALL_200" = true ]; then
  pass_test "Internal API allows 11+ requests/min (higher rate limit of 100/min)"
else
  fail_test "Internal API allows 11+ requests/min" "Got unexpected status $INTERNAL_FAIL_STATUS (expected all 200)"
fi

# ─────────────────────────────────────────────────────────
# TEST 10.4: External token should NOT access internal API
# ─────────────────────────────────────────────────────────
echo ""
echo -e "${YELLOW}TEST 10.4: External token cannot access internal API (scope enforcement)${NC}"

call_api "GET" "$GATEWAY/internal/v1/orders" \
  -H "Authorization: Bearer $EXTERNAL_TOKEN"

assert_status "$LAST_STATUS" "403" "GET /internal/v1/orders with EXTERNAL_TOKEN returns 403 (forbidden)"

echo -e "  ${BLUE}Response body:${NC}"
echo "$LAST_BODY" | head -c 300
echo ""
