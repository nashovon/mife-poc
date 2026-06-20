#!/bin/bash
# ──────────────────────────────────────────────────────────
# MIFE POC — Integration Test Helper
# ──────────────────────────────────────────────────────────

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

# Automatically register print_summary on script exit
trap print_summary EXIT

GATEWAY="http://localhost:8280"

# Centralized API calling function that prints the request and response
# Syntax: call_api <METHOD> <URL> [CURL_ARGS...]
call_api() {
  local method="$1"
  local url="$2"
  shift 2

  # Format the curl command for printing, masking long tokens for readability
  local print_args=()
  local mask=false
  for arg in "$@"; do
    if [ "$mask" = true ]; then
      # Mask the token
      print_args+=("\"Bearer ${arg:0:15}...[truncated]\"")
      mask=false
    elif [ "$arg" = "-H" ] || [ "$arg" = "--header" ]; then
      print_args+=("$arg")
    elif [[ "$arg" == "Authorization: Bearer "* ]]; then
      local token="${arg#Authorization: Bearer }"
      print_args+=("\"Authorization: Bearer ${token:0:15}...[truncated]\"")
    else
      print_args+=("\"$arg\"")
    fi
    if [[ "$arg" == "Bearer" ]]; then
      mask=true
    fi
  done

  echo -e "  ${BLUE}[Request]:${NC} curl -s -X $method \"$url\" ${print_args[*]}"
  
  local resp
  resp=$(curl -s -w "\n%{http_code}" -X "$method" "$url" "$@")
  
  LAST_STATUS=$(echo "$resp" | tail -n1)
  LAST_BODY=$(echo "$resp" | sed '$d')
  
  echo -e "  ${BLUE}[Response Status]:${NC} $LAST_STATUS"
  echo -e "  ${BLUE}[Response Body]:${NC} $LAST_BODY"
}
