#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

echo -e "${BLUE}================================================================${NC}"
echo -e "${BLUE}  Running MIFE POC Integrated Test Suite                        ${NC}"
echo -e "${BLUE}================================================================${NC}"

# Source the tokens
if [ ! -f "$SCRIPT_DIR/tokens.env" ]; then
    echo -e "${RED}ERROR: tokens.env not found. Did you run setup.sh?${NC}"
    exit 1
fi

FAILED_TESTS=()

run_test_script() {
    local script="$1"
    local desc="$2"
    echo ""
    echo -e "${YELLOW}Executing $desc ($script)...${NC}"
    if "$SCRIPT_DIR/$script"; then
        echo -e "${GREEN}✓ $desc SUCCESSFUL${NC}"
    else
        echo -e "${RED}✗ $desc FAILED${NC}"
        FAILED_TESTS+=("$script: $desc")
    fi
}

run_test_script "test-01-token-alignment.sh" "TEST 01: Token Alignment"
run_test_script "test-02-header-alignment.sh" "TEST 02: Header Alignment"
run_test_script "test-03-parameter-alignment.sh" "TEST 03: Parameter Alignment"
run_test_script "test-04-rate-limiting.sh" "TEST 04: Rate Limiting"
run_test_script "test-05-sb-protection.sh" "TEST 05: Southbound Protection"
run_test_script "test-06-queue-behavior.sh" "TEST 06: Queue Behavior & Limit"
run_test_script "test-07-authentication.sh" "TEST 07: Auth per API & Scopes"
run_test_script "test-08-soap-to-rest.sh" "TEST 08: SOAP to REST Transformation"
run_test_script "test-09-rest-to-soap.sh" "TEST 09: REST to SOAP Transformation"
run_test_script "test-10-internal-external.sh" "TEST 10: Internal & External Separation"

echo ""
echo -e "${BLUE}================================================================${NC}"
if [ ${#FAILED_TESTS[@]} -eq 0 ]; then
    echo -e "${GREEN}  ALL POC TESTS PASSED SUCCESSFULLY!                            ${NC}"
    echo -e "${BLUE}================================================================${NC}"
    exit 0
else
    echo -e "${RED}  THE FOLLOWING POC TESTS FAILED:                               ${NC}"
    for ft in "${FAILED_TESTS[@]}"; do
        echo -e "${RED}    - $ft${NC}"
    done
    echo -e "${BLUE}================================================================${NC}"
    exit 1
fi
