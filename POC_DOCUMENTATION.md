# Multi-Interface Front-End (MIFE) Hybrid POC (WSO2 APIM + Kong)
## Complete System Architecture & Reference Documentation

This document provides a highly detailed engineering guide to the Multi-Interface Front-End (MIFE) Proof of Concept (POC) middleware layer. It details the directory structure, data flows, API contracts, custom plugin mechanics, and testing procedures for the **Hybrid Architecture (WSO2 APIM + Kong)**.

---

## 1. Architectural Blueprint & Data Flow

The MIFE layer sits between client applications (Northbound) and backend web services (Southbound). 

- **Control & Key Management Plane**: **WSO2 API Manager (v4.3.0)** acts as the Control Plane and Key Manager. It registers OAuth2 applications via Dynamic Client Registration (DCR) and issues signed RS256 JWT tokens.
- **Data Plane / Runtime Proxy**: **Kong API Gateway (v3.6)** acts as the runtime Data Plane. It validates the WSO2-signed RS256 JWT tokens, extracts claims (mapping `sub` to identify consumers), handles rate limiting, maps headers and parameters, translates SOAP/REST payloads, and handles request queueing via a custom Lua plugin.

```mermaid
sequenceDiagram
    autonumber
    actor Client as Northbound Client (Curl/App)
    participant APIM as WSO2 APIM Key Manager (Port 9443)
    participant GW as Kong API Gateway (Port 8280)
    participant Mem as ngx.shared.kong (Shared Memory)
    participant BE as Mock Southbound Backend (Port 8080)

    Note over Client, APIM: Setup / Token Generation
    Client->>APIM: POST /oauth2/token (client credentials / password grant)
    APIM-->>Client: Returns RS256 JWT Access Token

    Note over Client, GW: Northbound Request (e.g. POST /external/v1/orders)
    Client->>GW: HTTP Request + Bearer JWT + Client Headers
    
    Note over GW: [Access Phase]
    Note over GW: 1. Decode & verify JWT signature/expiration
    Note over GW: 2. Enforce API Scopes (e.g. orders:write)
    
    rect rgb(200, 220, 240)
        Note over GW, Mem: 3. Rate Limit Check (Shared memory dict lookup)
        GW->>Mem: Check/Incr req counter (10/min ext, 100/min int)
        Mem-->>GW: Limit status (Success or HTTP 429)
    end

    Note over GW: 4. Token Alignment: Generate deterministic X-SB-Auth-Token
    Note over GW: 5. Header Alignment: Map/Add/Strip headers
    Note over GW: 6. Parameter Alignment: Transform queries/paths/body JSON

    rect rgb(220, 240, 220)
        Note over GW, Mem: 7. Southbound protection check
        GW->>Mem: Check active connections (limit: 3 ext, 50 int)
        Mem-->>GW: Concurrency status (Success or HTTP 503 Reject)
    end

    GW->>BE: Southbound Request + Translated Headers & Payloads
    BE-->>GW: Southbound Response (JSON or XML SOAP)
    
    Note over GW: [Body Filter / Log Phase]
    Note over GW: 8. SOAP to REST or REST to SOAP translation (if configured)
    Note over GW: 9. Separation: Strip internal fields (costPrice, internalNotes, etc.)
    Note over GW: 10. Decrement Southbound Concurrency counter
    
    GW-->>Client: Cleaned HTTP Response
```

---

## 2. Workspace Directory Structure

The repository is structured as follows:

```text
mife-poc/
├── docker-compose.yml              # Provisions WSO2 APIM, Kong, and Spring Boot Mock Backend
├── pom.xml                         # Parent Maven POM (mock-backend)
├── README.md                       # Project overview and quickstart guide
├── POC_DOCUMENTATION.md            # This detailed architectural documentation
├── api_journey_documentation.md    # End-to-end trace routes of all integration tests
│
├── apim-resources/                 # WSO2 API Manager Configuration & Code
│   ├── Dockerfile                  # Builds WSO2 APIM base image
│   └── deployment.toml             # Configuration for APIM (database, user store defaults)
│
├── kong-resources/                 # Kong API Gateway Configuration & Code
│   ├── kong.yml                    # Declarative configuration (routes, services, plugin rules)
│   └── plugins/
│       └── mife-mediation/         # Custom Lua mediation plugin
│           ├── schema.lua          # Defines plugin config schema (is_internal, etc.)
│           └── handler.lua         # Lua implementation of all 12 mediation requirements
│
├── mock-backend/                   # Southbound (SB) Mock Spring Boot Application
│   ├── Dockerfile                  # Builds JVM runtime image
│   ├── pom.xml                     # Maven project descriptor
│   └── src/main/java/com/mife/mock/
│       ├── MockBackendApplication.java
│       ├── controller/
│       │   ├── MockOrderController.java      # Serves /sb/orders
│       │   ├── MockCustomerController.java   # Serves /sb/customers
│       │   ├── MockSoapPaymentController.java # Serves SOAP /sb/soap/payments
│       │   └── HealthController.java         # Actuator health endpoint
│       ├── model/                            # Data model schemas (Order, Customer, etc.)
│       └── filter/
│           └── SbHeaderLoggingFilter.java    # Logs incoming X-SB-* headers to stdout
│
└── scripts/                        # Automated Integration Test Suite
    ├── setup.sh                    # Compiles code, boots containers, registers APIM users, gets tokens
    ├── test-all.sh                 # Master script to run all 10 tests in sequence
    ├── tokens.env                  # Stores generated JWT tokens for different scopes
    ├── test-01-token-alignment.sh
    ├── test-02-header-alignment.sh
    ├── test-03-parameter-alignment.sh
    ├── test-04-rate-limiting.sh
    ├── test-05-sb-protection.sh
    ├── test-06-queue-behavior.sh
    ├── test-07-authentication.sh
    ├── test-08-soap-to-rest.sh
    ├── test-09-rest-to-soap.sh
    └── test-10-internal-external.sh
```

---

## 3. Detailed Route Map & API Contracts

All Northbound endpoints are exposed on Kong gateway port `8280`. Below is the complete contract mapping:

| Northbound (NB) URL | Method | Auth Scope | Rate Limit | Mapped Southbound (SB) Endpoint | Transformation / Mediation Action |
|---------------------|--------|------------|------------|---------------------------------|-----------------------------------|
| `/external/v1/orders` | `GET` | `orders:read` | 10/min | `/sb/orders` | Parameter maps status; injects paging defaults; strips internal fields on response. |
| `/external/v1/orders` | `POST` | `orders:write` | 10/min | `/sb/orders` | Strips internal fields from the response payload. |
| `/external/v1/orders/{id}` | `GET` | `orders:read` | 10/min | `/sb/orders/{id}` | Maps query parameters to path variables. |
| `/external/v1/customers/{id}` | `GET` | `customers:read` | 10/min | `/sb/customers/{id}` | Maps `include_details=true` $\to$ `detailLevel=FULL`. |
| `/external/v1/bulk-orders` | `POST` | `orders:write` | 10/min | `/sb/orders` | **Asynchronous Queue**: returns HTTP 202; background worker drains request to SB. |
| `/external/v1/soap/orders` | `POST` | `orders:read` | 10/min | `/sb/orders/{id}` | **SOAP $\to$ REST**: Extracts order ID from SOAP XML payload and queries REST backend. |
| `/external/v1/payments` | `POST` | `payments:write` | 10/min | `/sb/soap/payments` | **REST $\to$ SOAP**: Converts JSON request payload to SOAP XML body for the backend payment service. |
| `/internal/v1/orders` | `GET` | `internal:orders:read` | 100/min | `/sb/orders` | Internal Route: passes all internal fields (cost price, internal notes, etc.) untouched. |
| `/internal/v1/customers/{id}`| `GET` | `internal:customers:read` | 100/min | `/sb/customers/{id}` | Internal Route: passes all customer details untouched. |
| `/internal/v1/queue/status` | `GET` | `internal:admin` | 100/min | *None (Exposed from Kong)* | Returns queueSize and queueCapacity statistics directly. |

---

## 4. Payload Examples

### A. Orders (`GET /external/v1/orders`)
**Northbound Request:**
`GET /external/v1/orders?status=active` (using standard bearer token with `orders:read` scope)

**Southbound Request Mapped:**
`GET /sb/orders?status=ACTIVE&pageSize=20&pageStart=0`

**Southbound Response (Raw from Spring Boot Backend):**
```json
{
  "orders": [
    {
      "id": "1",
      "orderId": "ORD-001",
      "customerName": "Alice Johnson",
      "product": "Enterprise License - Gold",
      "amount": 2500.0,
      "status": "ACTIVE",
      "createdAt": "2025-01-15T10:30:00Z",
      "internalNotes": "Priority customer - expedited processing",
      "costPrice": 1800.0,
      "supplierCode": "SUP-ACME-001",
      "internalId": "INT-ORD-0001",
      "debugInfo": "debug:order_pipeline=v2",
      "auditTrail": "Created by system|2025-01-15T10:30:00Z"
    }
  ]
}
```

**Northbound Response returned to External Client (Internal fields stripped):**
```json
{
  "orders": [
    {
      "id": "1",
      "orderId": "ORD-001",
      "customerName": "Alice Johnson",
      "product": "Enterprise License - Gold",
      "amount": 2500,
      "status": "ACTIVE",
      "createdAt": "2025-01-15T10:30:00Z"
    }
  ],
  "pageSize": 20,
  "pageStart": 0
}
```

---

## 5. Inner Workings of the Custom Kong Plugin (`mife-mediation`)

The mediation logic is implemented in Lua within [handler.lua](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua). It hooks into Nginx execution phases:

### A. The Access Phase (`MifeMediationHandler:access(conf)`)
Executes *before* proxying the request to the mock backend:
1. **JWT Verification**:
   - Decodes header and payload of Bearer tokens.
   - Enforces scopes and ensures the token hasn't expired (`exp`).
   - Prioritizes `payload.sub` (friendly username, e.g. `external-client`) over `payload.client_id` to prevent rate limit starvation.
2. **Rate Limiting**:
   - Tracks request counts in `ngx.shared.kong` by consumer/profile. Returns `429 Too Many Requests` if the limit is breached.
3. **Token Alignment**:
   - Generates the deterministic Southbound token: `Base64(HMAC-SHA256(sub .. ":" .. current_minute, "mife-sb-secret-key"))`.
   - Injects `X-SB-Auth-Token` and `X-SB-Client-Id` into outgoing headers and strips original client tokens.
4. **Header Alignment**:
   - Generates/preserves `X-Correlation-ID`. Maps `X-Request-ID` to `X-SB-Request-Id` and `X-Client-Name` to `X-SB-Source-System`. Strips forbidden headers like `Cookie`.
5. **Parameter & REST↔SOAP Alignment**:
   - Rewrites paths and mapping values. Converts JSON to SOAP XML for payments.
6. **Bulkhead Concurrency Guard**:
   - Rejects with `503 Service Unavailable` if active connections exceed the concurrency limit.
7. **Asynchronous Queue (`/bulk-orders`)**:
   - Enqueues requests, returns `202 Accepted`, and drains them asynchronously using a background timer process (`ngx.timer.at`).

### B. The Body Filter & Log Phases (`MifeMediationHandler:body_filter(conf)` / `log(conf)`)
Executes *after* receiving the response from the backend:
1. **SOAP↔REST Conversions**: Re-formats XML response bodies to JSON, and vice-versa.
2. **Response Stripping**: Recursively removes prohibited fields for external endpoints.
3. **Concurrency Release**: Decrements the bulkhead counter.

---

## 6. Execution & Test Verification

### Step 1: Initialize the Environment
Ensure your Docker runtime (e.g. Colima) is running. Execute the setup script:
```bash
cd /Users/shovon/Office/Projects/mife-poc
./scripts/setup.sh
```
This builds the Spring Boot backend JAR, boots WSO2 APIM, Kong, and mock-backend containers, and writes JWT access tokens to `scripts/tokens.env`.

### Step 2: Run the Test Suite
Trigger the test suite to execute all validations:
```bash
./scripts/test-all.sh
```
All 10 integration tests will output verification statements, culminating in a `ALL POC TESTS PASSED SUCCESSFULLY!` message.
