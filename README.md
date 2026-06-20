# MIFE POC — Kong API Gateway Middleware

This repository contains the complete Proof of Concept (POC) implementing a Multi-Interface Front-End (MIFE) layer. The middleware bridges Northbound (NB) clients and Southbound (SB) backend systems using a pure **Kong API Gateway** (DB-less mode) with a custom Lua plugin.

## Architecture Overview

The POC is organized into:
1. **Kong API Gateway (`/kong-resources`)**:
   - Runs on port **8280** in DB-less mode.
   - Powered by the custom Lua plugin `mife-mediation` which implements all NB↔SB alignments, rate limiting, OAuth scope checks, SOAP↔REST translations, and background request queueing.
2. **Mock Southbound Backend (`/mock-backend`)**:
   - A Spring Boot application running on port **8080** simulating southbound REST and SOAP systems.
3. **Automated Test Suite (`/scripts`)**:
   - 10 comprehensive bash test scripts validating every single functional requirement against the running gateway.

---

## Prerequisites
- **Docker & Docker Compose** (Colima runtime on macOS)
- **Java 17 or higher** (for compiling the mock backend)
- **Maven**
- **cURL**

---

## Quick Start (Build & Run Tests)

1. **Start the POC services (Docker mode)**:
   ```bash
   ./scripts/setup.sh
   ```
   This script compiles the Java mock backend package, starts both Kong and mock-backend containers via Docker Compose, waits for them to be healthy, and generates OAuth/JWT tokens saved to `scripts/tokens.env`.

2. **Run all integration tests**:
   ```bash
   ./scripts/test-all.sh
   ```
   This master script executes all test scripts in sequence and verifies that every requirement passes.

3. **Stop the services**:
   To tear down the containers:
   ```bash
   docker-compose down -v
   ```

---

## Requirement → Test Verification Mapping

| Req # | Functional Requirement | Test Script | Verification Details |
|---|---|---|---|
| **1** | **Token alignment** | `test-01-token-alignment.sh` | Verifies that NB JWT token is validated, stripped, and converted to the deterministic SB `X-SB-Auth-Token` and `X-SB-Client-Id` headers. |
| **2** | **Header alignment** | `test-02-header-alignment.sh` | Maps correlation tracking ID (`X-Correlation-ID`), maps request ID, adds gateway headers (`X-SB-Gateway`, `X-SB-Timestamp`), and strips prohibited headers (like `Cookie`). |
| **3** | **Parameter alignment** | `test-03-parameter-alignment.sh` | Rewrites query `orderId` to path parameters, maps query parameters value (`active` -> `ACTIVE`), applies default parameters, and maps `include_details` -> `detailLevel`. |
| **4** | **NB Rate limiting** | `test-04-rate-limiting.sh` | Applies and verifies different rate limits (10 req/min for external, 100 req/min for internal) and returns HTTP 429 upon limit breach. |
| **5, 6** | **SB protection (Reject)** | `test-05-sb-protection.sh` | Floods the orders endpoint to exceed the configured southbound concurrency limit (3), verifying HTTP 503 rejection. |
| **7, 8** | **SB protection (Queue & DLQ)** | `test-06-queue-behavior.sh` | Enqueues asynchronous requests, returns HTTP 202, processes requests in background, and rejects new requests with HTTP 503 when the queue capacity (5) is breached. |
| **9** | **Authentication per API** | `test-07-authentication.sh` | Enforces JWT presence/validity and checks specific scopes per endpoint (e.g. `orders:read` vs `orders:write`). |
| **10** | **SOAP to REST** | `test-08-soap-to-rest.sh` | Gateway accepts XML SOAP request on `/external/v1/soap/orders`, extracts `orderId`, makes a REST call to SB, and converts REST response back to a SOAP envelope. |
| **11** | **REST to SOAP** | `test-09-rest-to-soap.sh` | Gateway accepts JSON on `/external/v1/payments`, converts request to XML SOAP, calls SOAP SB payment service, and converts SOAP response back to JSON. |
| **12** | **Internal vs External APIs** | `test-10-internal-external.sh` | Separates APIs via paths `/external/...` and `/internal/...`. Verifies that internal APIs expose sensitive fields (e.g. `costPrice`, `internalNotes`) while external endpoints strip them. |

---

## Log Inspection

Logs can be viewed via:
- **Mock Southbound Backend Logs**: `docker logs mife-mock-backend`
- **Kong Gateway Logs**: `docker logs mife-kong`

---

## WSO2 Micro Integrator Mode (Local JVM)

This repository also includes a **WSO2 Micro Integrator-simulated architecture** running locally in JVM mode. It uses a custom Java class mediator library ([mediator-lib](file:///Users/shovon/Office/Projects/mife-poc/mediator-lib)) and a simulated gateway ([mife-gateway](file:///Users/shovon/Office/Projects/mife-poc/mife-gateway)) to perform the exact same NB↔SB alignments, transformations, and policy checks as the Kong gateway.

### Running WSO2 Mode

> [!IMPORTANT]
> Both the Kong (Docker) and WSO2 (Local JVM) gateways bind to the same host ports (`8280` and `8080`), so they **cannot be run at the same time**. You must stop one setup before starting the other.

1. **Stop Kong Docker Containers**:
   ```bash
   docker-compose down -v
   ```

2. **Build & Start WSO2 Gateway and Mock Backend**:
   ```bash
   ./scripts-wso2/setup.sh
   ```
   This script builds the Java packages, starts both `mife-gateway` and `mock-backend` as local background JVM processes, and generates JWT tokens saved to `scripts-wso2/tokens.env`.

3. **Run WSO2 Integration Tests**:
   ```bash
   ./scripts-wso2/test-all.sh
   ```
   This verifies all 10 integration requirements against the WSO2 gateway instance.

4. **Stop WSO2 Services**:
   ```bash
   pkill -f mife-gateway || true
   pkill -f mock-backend || true
   ```

### WSO2 Log Inspection

When running in WSO2 Mode, logs are written to the `logs/` directory:
- **Mock Southbound Backend Logs**: [mock-backend.log](file:///Users/shovon/Office/Projects/mife-poc/logs/mock-backend.log)
- **WSO2 Gateway Logs**: [mife-gateway-raw.log](file:///Users/shovon/Office/Projects/mife-poc/logs/mife-gateway-raw.log)

