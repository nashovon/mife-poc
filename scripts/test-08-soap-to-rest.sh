#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/tokens.env"
source "$SCRIPT_DIR/test_helper.sh"

echo ""
echo -e "${BLUE}╔══════════════════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║  TEST 08: SOAP to REST Transformation (Req 10)      ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# ─────────────────────────────────────────────────────────
# TEST 8.1: Send SOAP request and verify HTTP 200
# ─────────────────────────────────────────────────────────
echo -e "${YELLOW}TEST 8.1: Send SOAP request to /external/v1/soap/orders${NC}"

SOAP_BODY='<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ord="http://mife.com/orders">
  <soapenv:Body>
    <ord:GetOrder>
      <ord:orderId>ORD-001</ord:orderId>
      <ord:customerName>John Doe</ord:customerName>
    </ord:GetOrder>
  </soapenv:Body>
</soapenv:Envelope>'

call_api "POST" "$GATEWAY/external/v1/soap/orders" \
  --connect-timeout 10 --max-time 30 \
  -H "Authorization: Bearer $EXTERNAL_TOKEN" \
  -H "Content-Type: text/xml" \
  -H "SOAPAction: \"GetOrder\"" \
  -d "$SOAP_BODY"

assert_status "$LAST_STATUS" "200" "SOAP request to /external/v1/soap/orders returns 200"

# ─────────────────────────────────────────────────────────
# TEST 8.2: Verify response contains SOAP XML elements
# ─────────────────────────────────────────────────────────
echo ""
echo -e "${YELLOW}TEST 8.2: Verify response contains SOAP XML envelope${NC}"

FOUND_SOAP=false
if echo "$LAST_BODY" | grep -qi "soapenv:Envelope"; then
  FOUND_SOAP=true
elif echo "$LAST_BODY" | grep -qi "soap:Envelope"; then
  FOUND_SOAP=true
elif echo "$LAST_BODY" | grep -qi "Envelope"; then
  FOUND_SOAP=true
fi

if [ "$FOUND_SOAP" = true ]; then
  pass_test "Response contains SOAP Envelope element"
else
  fail_test "Response contains SOAP Envelope element" "Response does not contain any SOAP Envelope variant"
fi

echo -e "  ${BLUE}Response body (first 500 chars):${NC}"
echo "$LAST_BODY" | head -c 500
echo ""

# ─────────────────────────────────────────────────────────
# TEST 8.3: Check docker logs for REST call on backend
# ─────────────────────────────────────────────────────────
echo ""
echo -e "${YELLOW}TEST 8.3: Check docker logs for REST call to backend${NC}"

# Capture recent backend logs (last 50 lines)
BACKEND_LOGS=$(docker logs mife-mock-backend --tail 50 2>&1 || echo "ERROR_FETCHING_LOGS")

if [ -z "$BACKEND_LOGS" ] || echo "$BACKEND_LOGS" | grep -q "ERROR_FETCHING_LOGS"; then
  fail_test "Backend logs accessible" "Could not fetch backend logs. Check logs/mock-backend.log or docker logs."
else
  # Check if the backend received a REST-style call with orderId
  if echo "$BACKEND_LOGS" | grep -qi "orders.*orderId\|/sb/orders\|orderId.*ORD-001"; then
    pass_test "Backend logs show REST call with orderId (SOAP→REST transformation confirmed)"
  else
    # Also check for any /orders endpoint hit as a weaker signal
    if echo "$BACKEND_LOGS" | grep -qi "/orders\|ORD-001"; then
      pass_test "Backend logs show /orders endpoint was hit (likely SOAP→REST transformation)"
    else
      fail_test "Backend logs show REST call to /sb/orders" "No evidence of REST call with orderId in recent backend logs"
      echo -e "  ${BLUE}Recent backend logs:${NC}"
      echo "$BACKEND_LOGS" | tail -20
    fi
  fi
fi
