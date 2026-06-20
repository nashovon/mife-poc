#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/tokens.env"
source "$SCRIPT_DIR/test_helper.sh"

echo ""
echo -e "${BLUE}╔══════════════════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║  TEST 07: Authentication per API (Req 9)             ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# TEST 7.1: Valid token with correct scope
echo -e "${YELLOW}TEST 7.1: Send valid token with correct scope (orders:read), verify 200${NC}"
call_api "GET" "$GATEWAY/external/v1/orders" -H "Authorization: Bearer $EXTERNAL_TOKEN"
assert_status "$LAST_STATUS" "200" "Valid scope succeeds"

# TEST 7.2: Missing token
echo ""
echo -e "${YELLOW}TEST 7.2: Send request without token, verify 401${NC}"
call_api "GET" "$GATEWAY/external/v1/orders"
assert_status "$LAST_STATUS" "401" "Missing token returns 401"

# TEST 7.3: Invalid token
echo ""
echo -e "${YELLOW}TEST 7.3: Send invalid/corrupt token, verify 401${NC}"
call_api "GET" "$GATEWAY/external/v1/orders" -H "Authorization: Bearer $INVALID_TOKEN"
assert_status "$LAST_STATUS" "401" "Invalid token returns 401"

# TEST 7.4: Valid token with wrong scope
echo ""
echo -e "${YELLOW}TEST 7.4: Send token with scope orders:read to write endpoint (POST /orders), verify 403${NC}"
BODY='{"product":"test"}'
call_api "POST" "$GATEWAY/external/v1/orders" \
  -H "Authorization: Bearer $LIMITED_TOKEN" \
  -H "Content-Type: application/json" \
  -d "$BODY"
assert_status "$LAST_STATUS" "403" "Wrong scope returns 403 Forbidden"

# TEST 7.5: External token on internal API
echo ""
echo -e "${YELLOW}TEST 7.5: Send external token to internal endpoint, verify 403${NC}"
call_api "GET" "$GATEWAY/internal/v1/orders" -H "Authorization: Bearer $EXTERNAL_TOKEN"
assert_status "$LAST_STATUS" "403" "External token accessing internal API returns 403"
