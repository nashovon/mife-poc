# MIFE POC — Hybrid API Gateway (WSO2 APIM + Kong)

This repository contains the complete Proof of Concept (POC) implementing a Multi-Interface Front-End (MIFE) layer in a **Hybrid Architecture** where **WSO2 API Manager (v4.3.0)** acts as the Management / Key Manager Plane and **Kong API Gateway (v3.6)** acts as the runtime Data Plane.

## Architecture Overview

The system consists of the following components running in Docker:
1. **WSO2 API Manager (`apim`)**:
   - Management Plane / Key Manager (port **9443**).
   - Handles OAuth2 client registration (via DCR) and issues signed RS256 JWT tokens.
2. **Kong API Gateway (`kong`)**:
   - Runtime Data Plane / Gateway Proxy (port **8280**).
   - Powered by a custom Lua plugin (`mife-mediation`) which handles JWT validation, header and parameter alignment, rate limiting, southbound protection, and SOAP/REST transformations.
3. **Mock Southbound Backend (`mock-backend`)**:
   - A Spring Boot application (port **8080**) simulating southbound REST and SOAP systems.
4. **Automated Test Suite (`/scripts`)**:
   - 10 comprehensive bash integration test scripts validating every single functional requirement against the running hybrid gateway.

```
Client (Northbound)
   │ (HTTPS on port 8280)
   ▼
Kong API Gateway (Data Plane)  ◄───(OAuth2 JWT validation)───►  WSO2 API Manager (Control Plane)
   │ (custom Lua plugin)                                        (Console on port 9443)
   ▼
Mock Southbound Backend (Spring Boot, port 8080)
```

---

## Prerequisites
- **Docker & Docker Compose** (Colima runtime on macOS)
- **Java 17 or higher** (for compiling the mock backend)
- **Maven**
- **cURL**

---

## Quick Start (Build & Run Tests)

1. **Start the POC services**:
   ```bash
   ./scripts/setup.sh
   ```
   This script compiles the Java mock backend package, starts WSO2 APIM, Kong, and mock-backend containers via Docker Compose, registers test users and client apps via WSO2 APIs, and generates OAuth/JWT tokens saved to `scripts/tokens.env`.

2. **Run all integration tests**:
   ```bash
   ./scripts/test-all.sh
   ```
   This master script executes all test scripts in sequence and verifies that every requirement passes.

3. **Stop the services**:
   To tear down the containers and clean up volumes:
   ```bash
   docker-compose down -v
   ```

---

## Requirement → Test Verification Mapping

| Req # | Functional Requirement | Test Script | Verification Details |
|---|---|---|---|
| **1** | **Token alignment** | [test-01-token-alignment.sh](file:///Users/shovon/Office/Projects/mife-poc/scripts/test-01-token-alignment.sh) | Verifies that NB JWT token is validated, stripped, and converted to the deterministic SB `X-SB-Auth-Token` and `X-SB-Client-Id` headers. |
| **2** | **Header alignment** | [test-02-header-alignment.sh](file:///Users/shovon/Office/Projects/mife-poc/scripts/test-02-header-alignment.sh) | Maps correlation tracking ID (`X-Correlation-ID`), maps request ID, adds gateway headers (`X-SB-Gateway`, `X-SB-Timestamp`), and strips prohibited headers (like `Cookie`). |
| **3** | **Parameter alignment** | [test-03-parameter-alignment.sh](file:///Users/shovon/Office/Projects/mife-poc/scripts/test-03-parameter-alignment.sh) | Rewrites query `orderId` to path parameters, maps query parameters value (`active` -> `ACTIVE`), applies default parameters, and maps `include_details` -> `detailLevel`. |
| **4** | **NB Rate limiting** | [test-04-rate-limiting.sh](file:///Users/shovon/Office/Projects/mife-poc/scripts/test-04-rate-limiting.sh) | Applies and verifies different rate limits (10 req/min for external, 100 req/min for internal) and returns HTTP 429 upon limit breach. |
| **5, 6** | **SB protection (Reject)** | [test-05-sb-protection.sh](file:///Users/shovon/Office/Projects/mife-poc/scripts/test-05-sb-protection.sh) | Floods the orders endpoint to exceed the configured southbound concurrency limit (3), verifying HTTP 503 rejection. |
| **7, 8** | **SB protection (Queue & DLQ)** | [test-06-queue-behavior.sh](file:///Users/shovon/Office/Projects/mife-poc/scripts/test-06-queue-behavior.sh) | Enqueues asynchronous requests, returns HTTP 202, processes requests in background, and rejects new requests with HTTP 503 when the queue capacity (5) is breached. |
| **9** | **Authentication per API** | [test-07-authentication.sh](file:///Users/shovon/Office/Projects/mife-poc/scripts/test-07-authentication.sh) | Enforces JWT presence/validity and checks specific scopes per endpoint (e.g. `orders:read` vs `orders:write`). |
| **10** | **SOAP to REST** | [test-08-soap-to-rest.sh](file:///Users/shovon/Office/Projects/mife-poc/scripts/test-08-soap-to-rest.sh) | Gateway accepts XML SOAP request on `/external/v1/soap/orders`, extracts `orderId`, makes a REST call to SB, and converts REST response back to a SOAP envelope. |
| **11** | **REST to SOAP** | [test-09-rest-to-soap.sh](file:///Users/shovon/Office/Projects/mife-poc/scripts/test-09-rest-to-soap.sh) | Gateway accepts JSON on `/external/v1/payments`, converts request to XML SOAP, calls SOAP SB payment service, and converts SOAP response back to JSON. |
| **12** | **Internal vs External APIs** | [test-10-internal-external.sh](file:///Users/shovon/Office/Projects/mife-poc/scripts/test-10-internal-external.sh) | Separates APIs via paths `/external/...` and `/internal/...`. Verifies that internal APIs expose sensitive fields (e.g. `costPrice`, `internalNotes`) while external endpoints strip them. |

---

## Log Inspection

Logs can be viewed via:
- **Mock Southbound Backend Logs**: `docker logs mife-mock-backend`
- **Kong Gateway Logs**: `docker logs mife-kong`
- **WSO2 API Manager Logs**: `docker logs mife-apim`
