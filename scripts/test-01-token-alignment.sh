#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/tokens.env"
source "$SCRIPT_DIR/test_helper.sh"

echo ""
echo -e "${BLUE}╔══════════════════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║  TEST 01: Token Alignment (Req 1)                    ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# TEST 1.1: Valid token alignment
echo -e "${YELLOW}TEST 1.1: Send valid NB token, check SB token generation${NC}"
call_api "GET" "$GATEWAY/external/v1/orders" -H "Authorization: Bearer $EXTERNAL_TOKEN"
assert_status "$LAST_STATUS" "200" "Valid NB token returns 200"

# Check mock backend logs for token alignment headers
sleep 0.5
BACKEND_LOGS=$(docker logs mife-mock-backend --tail 40 2>/dev/null || echo "")

if echo "$BACKEND_LOGS" | grep -q "X-SB-Auth-Token"; then
  pass_test "SB received X-SB-Auth-Token header"
else
  fail_test "SB received X-SB-Auth-Token header" "X-SB-Auth-Token not found in backend log"
fi

if echo "$BACKEND_LOGS" | grep -q "X-SB-Client-Id: external-client"; then
  pass_test "SB received correct X-SB-Client-Id: external-client"
else
  fail_test "SB received correct X-SB-Client-Id: external-client" "Client identity not found in backend log"
fi

# TEST 1.2: NB token not blindly forwarded
echo ""
echo -e "${YELLOW}TEST 1.2: Verify NB Authorization token is NOT forwarded to SB${NC}"
if echo "$BACKEND_LOGS" | grep -i "Authorization" | grep -q "$EXTERNAL_TOKEN"; then
  fail_test "NB JWT token is NOT forwarded to SB" "NB Token was found in backend log!"
else
  pass_test "NB JWT token is NOT forwarded to SB"
fi

# TEST 1.3: Invalid token rejected
echo ""
echo -e "${YELLOW}TEST 1.3: Send invalid NB token, verify rejection${NC}"
call_api "GET" "$GATEWAY/external/v1/orders" -H "Authorization: Bearer $INVALID_TOKEN"
assert_status "$LAST_STATUS" "401" "Invalid token rejected with 401"
if echo "$LAST_BODY" | grep -q "INVALID_TOKEN"; then
  pass_test "Error response contains INVALID_TOKEN code"
else
  fail_test "Error response contains INVALID_TOKEN code" "Got body: $LAST_BODY"
fi

# TEST 1.4: Missing token rejected
echo ""
echo -e "${YELLOW}TEST 1.4: Send request without token, verify rejection${NC}"
call_api "GET" "$GATEWAY/external/v1/orders"
assert_status "$LAST_STATUS" "401" "Missing token rejected with 401"
