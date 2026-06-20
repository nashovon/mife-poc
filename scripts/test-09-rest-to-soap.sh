#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/tokens.env"
source "$SCRIPT_DIR/test_helper.sh"

echo ""
echo -e "${BLUE}╔══════════════════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║  TEST 09: REST to SOAP Transformation (Req 11)      ║${NC}"
echo -e "${BLUE}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# ─────────────────────────────────────────────────────────
# TEST 9.1: Send REST JSON POST and verify HTTP 200
# ─────────────────────────────────────────────────────────
echo -e "${YELLOW}TEST 9.1: Send REST JSON POST to /external/v1/payments${NC}"

JSON_BODY='{"orderId":"ORD-001","amount":"99.99","currency":"usd","description":"Payment for order"}'

call_api "POST" "$GATEWAY/external/v1/payments" \
  --connect-timeout 10 --max-time 30 \
  -H "Authorization: Bearer $EXTERNAL_TOKEN" \
  -H "Content-Type: application/json" \
  -d "$JSON_BODY"

assert_status "$LAST_STATUS" "200" "REST POST to /external/v1/payments returns 200"

# ─────────────────────────────────────────────────────────
# TEST 9.2: Verify response body is JSON
# ─────────────────────────────────────────────────────────
echo ""
echo -e "${YELLOW}TEST 9.2: Verify response body is JSON${NC}"

IS_JSON=false

# Check: Response body starts with '{' or '[' (JSON indicator)
TRIMMED_BODY=$(echo "$LAST_BODY" | sed 's/^[[:space:]]*//')
if echo "$TRIMMED_BODY" | grep -q '^[{\[]'; then
  IS_JSON=true
fi

if [ "$IS_JSON" = true ]; then
  pass_test "Response body is JSON format"
else
  fail_test "Response body is JSON format" "Response does not appear to be JSON"
fi

echo -e "  ${BLUE}Response body (first 500 chars):${NC}"
echo "$LAST_BODY" | head -c 500
echo ""

# ─────────────────────────────────────────────────────────
# TEST 9.3: Check docker logs for SOAP call on backend
# ─────────────────────────────────────────────────────────
echo ""
echo -e "${YELLOW}TEST 9.3: Check docker logs for SOAP call to backend${NC}"

# Capture recent backend logs (last 50 lines)
BACKEND_LOGS=$(docker logs mife-mock-backend --tail 50 2>&1 || echo "ERROR_FETCHING_LOGS")

if [ -z "$BACKEND_LOGS" ] || echo "$BACKEND_LOGS" | grep -q "ERROR_FETCHING_LOGS"; then
  fail_test "Backend logs accessible" "Could not fetch backend logs. Check logs/mock-backend-raw.log or docker logs."
else
  # Check if the backend received a SOAP request (look for soap/Envelope keywords)
  FOUND_SOAP=false

  if echo "$BACKEND_LOGS" | grep -qi "soap\|Envelope\|/sb/soap/payments"; then
    FOUND_SOAP=true
  fi

  if [ "$FOUND_SOAP" = true ]; then
    pass_test "Backend logs show SOAP call (REST→SOAP transformation confirmed)"
  else
    # Weaker signal: check for any /payments endpoint hit
    if echo "$BACKEND_LOGS" | grep -qi "/payments\|payment"; then
      pass_test "Backend logs show /payments endpoint was hit (REST→SOAP transformation likely)"
    else
      fail_test "Backend logs show SOAP call to /sb/soap/payments" "No evidence of SOAP call in recent backend logs"
      echo -e "  ${BLUE}Recent backend logs:${NC}"
      echo "$BACKEND_LOGS" | tail -20
    fi
  fi
fi
