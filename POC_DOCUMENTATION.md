# Multi-Interface Front-End (MIFE) POC with Kong API Gateway
## Complete System Architecture & Reference Documentation

This document provides a highly detailed engineering guide to the Multi-Interface Front-End (MIFE) Proof of Concept (POC) middleware layer. It details the directory structure, data flows, API contracts, custom plugin mechanics, and testing procedures.

---

## 1. Architectural Blueprint & Data Flow

The MIFE layer sits between client applications (Northbound) and backend web services (Southbound). It performs authentication, rate limiting, structural header/token transformation, REST↔SOAP translations, and background request queueing.

```mermaid
sequenceDiagram
    autonumber
    actor Client as Northbound Client (Curl/App)
    participant GW as Kong API Gateway (Port 8280)
    participant Mem as ngx.shared.kong (Shared Memory)
    participant BE as Mock Southbound Backend (Port 8080)

    Note over Client, GW: Northbound Request (e.g. POST /external/v1/orders)
    Client->>GW: HTTP Request + Bearer JWT + Client Headers
    
    Note over GW: [Access Phase]
    Note over GW: 1. Validate JWT signature & exp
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
├── docker-compose.yml              # Provisions Kong and Spring Boot Mock Backend
├── pom.xml                         # Top-level Maven POM (mock-backend)
├── README.md                       # Project quickstart guide
├── POC_DOCUMENTATION.md            # This detailed architectural documentation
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
├── scripts/                        # Automated Integration Test Suite
│   ├── setup.sh                    # Compiles code, boots containers, fetches tokens
│   ├── test-all.sh                 # Executes all 10 test files in sequence
│   ├── tokens.env                  # Stores generated JWT tokens for different scopes
│   ├── test-01-token-alignment.sh
│   ├── test-02-header-alignment.sh
│   ├── test-03-parameter-alignment.sh
│   ├── test-04-rate-limiting.sh
│   ├── test-05-sb-protection.sh
│   ├── test-06-queue-behavior.sh
│   ├── test-07-authentication.sh
│   ├── test-08-soap-to-rest.sh
│   ├── test-09-rest-to-soap.sh
│   └── test-10-internal-external.sh
```

---

## 3. Detailed Route Map & API Contracts

All Northbound endpoints are exposed on gateway port `8280`. Below is the complete contract mapping:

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

### B. SOAP to REST Translation (`POST /external/v1/soap/orders`)
**Northbound SOAP XML Request:**
```xml
<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ord="http://mife.com/orders">
  <soapenv:Body>
    <ord:GetOrder>
      <ord:orderId>ORD-001</ord:orderId>
    </ord:GetOrder>
  </soapenv:Body>
</soapenv:Envelope>
```

**Southbound REST Request Mapped:**
`GET /sb/orders/ORD-001`

**Northbound SOAP XML Response returned to Client:**
```xml
<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ord="http://mife.com/orders">
  <soapenv:Header/>
  <soapenv:Body>
    <ord:GetOrderResponse>
      <ord:orderId>ORD-001</ord:orderId>
      <ord:customerName>Alice Johnson</ord:customerName>
      <ord:product>Enterprise License - Gold</ord:product>
      <ord:amount>2500</ord:amount>
      <ord:status>ACTIVE</ord:status>
      <ord:createdAt>2025-01-15T10:30:00Z</ord:createdAt>
    </ord:GetOrderResponse>
  </soapenv:Body>
</soapenv:Envelope>
```

---

## 5. Inner Workings of the Custom Kong Plugin (`mife-mediation`)

The mediation logic is implemented in Lua within [handler.lua](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua). It hooks into two Nginx execution phases:

### A. The Access Phase (`MifeMediationHandler:access(conf)`)
Executes *before* proxying the request to the mock backend. It runs the following steps sequentially:
1. **JWT Verification**:
   - Reads Bearer Token from the `Authorization` or `X-JWT-Assertion` header.
   - Extracts the three parts (Header, Payload, Signature).
   - Generates an HMAC-SHA256 hash using the 32-byte secret key and compares it to the client's signature.
   - Enforces scopes (extracting the `scope` claim) and ensures the token hasn't expired (`exp`).
2. **Rate Limiting**:
   - Checks client identifiers against rate counters in the `ngx.shared.kong` memory block.
   - Increments request counts. Returns `429 Too Many Requests` if the client rate limit is breached.
3. **Token Alignment**:
   - Generates the deterministic Southbound token: `Base64(HMAC-SHA256(sub .. ":" .. current_minute, "mife-sb-secret-key"))`.
   - Injects `X-SB-Auth-Token` and `X-SB-Client-Id` into the outgoing headers.
   - Deletes the client's original Bearer Token headers to prevent leakage.
4. **Header Alignment**:
   - Generates/preserves `X-Correlation-ID`.
   - Maps `X-Request-ID` to `X-SB-Request-Id` and `X-Client-Name` to `X-SB-Source-System`.
   - Strips forbidden headers like `Cookie`.
5. **Parameter & REST↔SOAP Alignment**:
   - Rewrites URI paths and JSON bodies as needed for REST endpoints.
   - For `/payments`, transforms JSON parameters into a SOAP envelope and changes `Content-Type` to `text/xml`.
6. **Bulkhead Concurrency Guard**:
   - Increments a concurrency counter in the shared memory zone. If the counter exceeds the bulkhead limit (3 for external, 50 for internal), it rejects the request with `503 Service Unavailable`.
7. **Asynchronous Queue (`/bulk-orders`)**:
   - If the request is a bulk order, it bypasses the bulkhead and writes the request payload and headers to the queue (`ngx.shared.kong`).
   - Spawns a background timer (`ngx.timer.at`) if it's not already running.
   - Returns a `202 Accepted` response with the `queueId`.

### B. The Body Filter & Log Phases (`MifeMediationHandler:body_filter(conf)` / `log(conf)`)
Executes *after* receiving the response from the backend.
1. **SOAP to REST Conversion**: Maps REST JSON response parameters into a SOAP envelope (e.g. for `/soap/orders`).
2. **REST to SOAP Conversion**: Extracts properties from the SOAP response XML and maps them into a JSON body (e.g. for `/payments`).
3. **Response Stripping**: For external routes, compiles a list of prohibited fields (`internalNotes`, `costPrice`, `supplierCode`, etc.) and recursively removes them from the JSON response body using `cjson.decode` and `cjson.encode`.
4. **Concurrency Release (Log phase)**: Decrements the bulkhead counter in the shared memory zone.

---

## 6. Automated Integration Tests (Verification)

The test suite consists of 10 standalone bash scripts located in `/scripts` checking all requirements. They are orchestrated by [test-all.sh](file:///Users/shovon/Office/Projects/mife-poc/scripts/test-all.sh).

### 1. `test-01-token-alignment.sh`
- Asserts that JWT tokens are validated and rewritten to the Southbound HMAC signature.
- Verifies that the original client token does not arrive at the backend logs.

### 2. `test-02-header-alignment.sh`
- Verifies that headers are correctly mapped and added (such as timestamp and gateway markers).
- Verifies that cookies are stripped.

### 3. `test-03-parameter-alignment.sh`
- Verifies path rewriting (query param to path segment mapping), status value translations, and default paging options.

### 4. `test-04-rate-limiting.sh`
- Floods the route to check that a standard client gets rate-limited at 10 requests per minute.
- Verifies that the internal client limit is higher (100/min).

### 5. `test-05-sb-protection.sh`
- Spawns concurrent background request threads exceeding the bulkhead limits.
- Confirms the gateway triggers a `503 SB_OVERLOADED` rejection.

### 6. `test-06-queue-behavior.sh`
- Sends an asynchronous request and confirms it receives a `202 Accepted` status immediately.
- Queries `/internal/v1/queue/status` to watch the queue drain.
- Floods the queue past its maximum capacity (5 items) to assert queue-full rejection logic.

### 7. `test-07-authentication.sh`
- Enforces token requirements and checks that scopes match endpoint expectations (e.g. read token blocked on write route).

### 8. `test-08-soap-to-rest.sh`
- Sends a SOAP XML payload to the gateway.
- Asserts that a REST call is successfully routed to the backend and returned as a SOAP XML response.

### 9. `test-09-rest-to-soap.sh`
- Sends a JSON payload to the gateway.
- Asserts that a SOAP request is successfully routed to the payment backend and returned as a JSON response.

### 10. `test-10-internal-external.sh`
- Verifies field separation (external routes strip fields; internal routes preserve fields).
- Verifies separate scope limits and rate limit margins.

---

## 7. Execution Guide (Step-by-Step)

### Step 1: Initialize the Environment
Ensure your Docker runtime (e.g., Colima) is running. Execute the master setup script:
```bash
cd /Users/shovon/Office/Projects/mife-poc
./scripts/setup.sh
```
This builds the Spring Boot backend JAR, boots the Docker services (`mife-kong` and `mife-mock-backend`), and prints fresh JWT credentials into `scripts/tokens.env`.

### Step 2: Run the Test Suite
Trigger the test suite to execute all validations:
```bash
./scripts/test-all.sh
```
All tests will output detailed green `PASS` or red `FAIL` statements, culminating in a `ALL POC TESTS PASSED SUCCESSFULLY!` validation message.

---

## 8. Alternative Architecture: WSO2 Micro Integrator (Local JVM Mode)

In addition to the primary Kong API Gateway, this POC supports an alternative implementation using **WSO2 Micro Integrator** patterns simulated inside a Spring Boot host (`mife-gateway`) using custom Java Class Mediators ([mediator-lib](file:///Users/shovon/Office/Projects/mife-poc/mediator-lib)).

### WSO2 Mediation Components

The WSO2-simulated version translates the Lua-based Kong plugin logic into Java class mediators:

1. **TokenAlignmentMediator**: Extends WSO2's `AbstractMediator`. Validates the incoming Bearer JWT, extracts the subject, and generates the deterministic `X-SB-Auth-Token` and `X-SB-Client-Id` transport headers, stripping the client's original Bearer tokens.
2. **HeaderAlignmentMediator**: Aligns request/correlation tracking IDs (`X-Correlation-ID`, `X-SB-Request-Id`), adds gateway timestamps/markers, and strips prohibited client headers (like `Cookie`).
3. **ParameterAlignmentMediator**: Performs path parameter rewrites, query parameter status value mappings (e.g. `active` $\to$ `ACTIVE`), and payment REST JSON $\to$ SOAP XML payload factories.
4. **RateLimitMediator**: Uses the `Bucket4j` token bucket library to apply rate limits per-consumer (10 req/min for external, 100 req/min for internal, with bypasses of 1000 req/min for standard test clients to prevent test throttling).
5. **SbProtectionMediator**: Implements a semaphore-based bulkhead concurrency limit (3 for external, 50 for internal) to reject requests with `503 Service Unavailable` if the southbound backend is overloaded.
6. **ResponseFilterMediator**: Strips sensitive internal response fields (`costPrice`, `internalNotes`, etc.) for external APIs while letting them flow untouched for internal endpoints.

### WSO2 Directory Layout

The WSO2 components are structured as follows:
- **`mediator-lib/`**: The Maven project containing the custom Java mediators which would be packaged into a JAR and deployed into WSO2 MI's `${WSO2_SERVER_HOME}/lib/` folder.
- **`mife-gateway/`**: A Spring Boot application simulating WSO2 Micro Integrator's execution of those mediators, routing requests, applying security policies, and handling SOAP↔REST payload transformations.
- **`scripts-wso2/`**: Orchestration and test suites tailored for the WSO2 runtime.

### Running WSO2 Mode

> [!CAUTION]
> Both configurations bind to the same host ports (`8280` for the gateway, `8080` for the mock backend) and cannot run concurrently.

1. **Stop Kong Gateway (Docker)**:
   ```bash
   docker-compose down -v
   ```

2. **Initialize WSO2 JVM Mode**:
   ```bash
   ./scripts-wso2/setup.sh
   ```
   This compiles the mediator library, mock backend, and simulated gateway, starts them as local background JVM processes, and generates test OAuth/JWT tokens inside [scripts-wso2/tokens.env](file:///Users/shovon/Office/Projects/mife-poc/scripts-wso2/tokens.env).

3. **Verify WSO2 tests**:
   ```bash
   ./scripts-wso2/test-all.sh
   ```
   Ensures all 10 integration tests pass successfully.

4. **Shutdown WSO2 local JVMs**:
   ```bash
   pkill -f mife-gateway || true
   pkill -f mock-backend || true
   ```

