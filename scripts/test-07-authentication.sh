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
echo -e "${BLUE}║  TEST 07: Authentication per API (Req 9)             ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# TEST 7.1: Valid token with correct scope
echo -e "${YELLOW}TEST 7.1: Send valid token with correct scope (orders:read), verify 200${NC}"
RESPONSE_VALID=$(curl -s -w "\n%{http_code}" -H "Authorization: Bearer $EXTERNAL_TOKEN" "$GATEWAY/external/v1/orders")
HTTP_STATUS_VALID=$(echo "$RESPONSE_VALID" | tail -n1)
assert_status "$HTTP_STATUS_VALID" "200" "Valid scope succeeds"

# TEST 7.2: Missing token
echo ""
echo -e "${YELLOW}TEST 7.2: Send request without token, verify 401${NC}"
RESPONSE_MISSING=$(curl -s -w "\n%{http_code}" "$GATEWAY/external/v1/orders")
HTTP_STATUS_MISSING=$(echo "$RESPONSE_MISSING" | tail -n1)
assert_status "$HTTP_STATUS_MISSING" "401" "Missing token returns 401"

# TEST 7.3: Invalid token
echo ""
echo -e "${YELLOW}TEST 7.3: Send invalid/corrupt token, verify 401${NC}"
RESPONSE_INVALID=$(curl -s -w "\n%{http_code}" -H "Authorization: Bearer $INVALID_TOKEN" "$GATEWAY/external/v1/orders")
HTTP_STATUS_INVALID=$(echo "$RESPONSE_INVALID" | tail -n1)
assert_status "$HTTP_STATUS_INVALID" "401" "Invalid token returns 401"

# TEST 7.4: Valid token with wrong scope
echo ""
echo -e "${YELLOW}TEST 7.4: Send token with scope orders:read to write endpoint (POST /orders), verify 403${NC}"
BODY='{"product":"test"}'
RESPONSE_SCOPE=$(curl -s -w "\n%{http_code}" \
  -H "Authorization: Bearer $LIMITED_TOKEN" \
  -H "Content-Type: application/json" \
  -d "$BODY" \
  "$GATEWAY/external/v1/orders")
HTTP_STATUS_SCOPE=$(echo "$RESPONSE_SCOPE" | tail -n1)
assert_status "$HTTP_STATUS_SCOPE" "403" "Wrong scope returns 403 Forbidden"

# TEST 7.5: External token on internal API
echo ""
echo -e "${YELLOW}TEST 7.5: Send external token to internal endpoint, verify 403${NC}"
RESPONSE_INT=$(curl -s -w "\n%{http_code}" -H "Authorization: Bearer $EXTERNAL_TOKEN" "$GATEWAY/internal/v1/orders")
HTTP_STATUS_INT=$(echo "$RESPONSE_INT" | tail -n1)
assert_status "$HTTP_STATUS_INT" "403" "External token accessing internal API returns 403"
