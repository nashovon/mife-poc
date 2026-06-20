#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/tokens.env"
source "$SCRIPT_DIR/test_helper.sh"

echo ""
echo -e "${BLUE}╔══════════════════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║  TEST 02: Header Alignment (Req 2)                   ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# TEST 2.1: Send Request with Correlation Tracking headers
echo -e "${YELLOW}TEST 2.1: Send custom correlation and tracking headers, verify SB receives them mapped${NC}"

CORR_ID="test-correlation-12345"
REQ_ID="test-request-67890"

call_api "GET" "$GATEWAY/external/v1/orders" \
  -H "Authorization: Bearer $EXTERNAL_TOKEN" \
  -H "X-Correlation-ID: $CORR_ID" \
  -H "X-Request-ID: $REQ_ID" \
  -H "X-Client-Name: MyClientApp" \
  -H "Cookie: session_id=abc123xyz"

assert_status "$LAST_STATUS" "200" "Forwarded successfully"

sleep 0.5
BACKEND_LOGS=$(docker logs mife-mock-backend --tail 40 2>/dev/null || echo "")

# Check header mapping
if echo "$BACKEND_LOGS" | grep -qi "X-Correlation-ID: $CORR_ID"; then
  pass_test "Correlation ID preserved: $CORR_ID"
else
  fail_test "Correlation ID preserved" "X-Correlation-ID not matched in backend log"
fi

if echo "$BACKEND_LOGS" | grep -qi "X-SB-Request-Id: $REQ_ID"; then
  pass_test "Request ID mapped to X-SB-Request-Id: $REQ_ID"
else
  fail_test "Request ID mapped to X-SB-Request-Id" "X-SB-Request-Id not matched in backend log"
fi

if echo "$BACKEND_LOGS" | grep -qi "X-SB-Source-System: MyClientApp"; then
  pass_test "Client Name mapped to X-SB-Source-System: MyClientApp"
else
  fail_test "Client Name mapped to X-SB-Source-System" "X-SB-Source-System not matched in backend log"
fi

# Check added required SB headers
if echo "$BACKEND_LOGS" | grep -qi "X-SB-Timestamp:"; then
  pass_test "Required header X-SB-Timestamp added"
else
  fail_test "Required header X-SB-Timestamp added"
fi

if echo "$BACKEND_LOGS" | grep -qi "X-SB-Gateway:"; then
  pass_test "Required header X-SB-Gateway added"
else
  fail_test "Required header X-SB-Gateway added"
fi

# Check removed headers
if echo "$BACKEND_LOGS" | grep -qi "Cookie:"; then
  fail_test "Cookie header removed" "Cookie header was forwarded to SB!"
else
  pass_test "Cookie header removed"
fi

# TEST 2.2: Send request without Correlation ID, verify one is generated
echo ""
echo -e "${YELLOW}TEST 2.2: Send request without correlation ID, verify automatic generation${NC}"

call_api "GET" "$GATEWAY/external/v1/orders" \
  -H "Authorization: Bearer $EXTERNAL_TOKEN"

assert_status "$LAST_STATUS" "200" "Request succeeded"

sleep 0.5
BACKEND_LOGS_GEN=$(docker logs mife-mock-backend --tail 40 2>/dev/null || echo "")

if echo "$BACKEND_LOGS_GEN" | grep -qi "X-Correlation-ID: "; then
  GEN_ID=$(echo "$BACKEND_LOGS_GEN" | grep -i "X-Correlation-ID:" | awk '{print $2}' | tr -d '\r')
  pass_test "Correlation ID generated: $GEN_ID"
else
  fail_test "Correlation ID generated" "No X-Correlation-ID found in backend log"
fi
