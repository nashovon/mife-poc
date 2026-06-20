# API Call Journeys: Hybrid API Gateway (WSO2 APIM + Kong)
## End-to-End Execution Flow for All 10 Integration Tests

This document traces the complete request-response journey of every API call made in the integration tests under the **Hybrid Architecture (WSO2 APIM + Kong)**.

---

## Technical Legend & Common Mechanics

### Gateway Ports
- **Northbound API Gateway (Kong)**: Port `8280`
- **WSO2 APIM (Control Plane / Key Manager)**: Port `9443` (Publisher/DevPortal/OAuth2 Token endpoint)
- **Mock Southbound Backend**: Port `8080` (accessible inside Docker as `http://mock-backend:8080`)

### Aligned Token Secret Key
The Kong Gateway uses the secret key `mife-sb-secret-key` to generate the deterministic HMAC-SHA256 southbound authorization token (`X-SB-Auth-Token`).

---

```carousel
## Test 01: Token Alignment (Req 1)
### Scenario: Valid Bearer JWT Token
Client sends a request with a valid Bearer JWT issued by WSO2 APIM. Kong must validate the JWT, extract the client identity, strip the client's token, and generate a deterministic `X-SB-Auth-Token` and `X-SB-Client-Id` header for the Southbound (SB) call.

```mermaid
sequenceDiagram
    autonumber
    Client->>Kong Gateway: GET /external/v1/orders (Auth: Bearer JWT)
    Note over Kong Gateway: Token Alignment:<br/>1. Decode & Verify JWT<br/>2. Extract sub claim ('external-client')<br/>3. Generate SB-Auth-Token (HMAC)
    Kong Gateway->>Mock Backend: GET /sb/orders (X-SB-Auth-Token, X-SB-Client-Id)
    Mock Backend-->>Kong Gateway: HTTP 200 (JSON Orders)
    Kong Gateway-->>Client: HTTP 200 (JSON Orders)
```

#### 1. Northbound Request (Client to Gateway)
*   **Method & URL**: `GET http://localhost:8280/external/v1/orders`
*   **Headers**:
    ```http
    Authorization: Bearer eyJ0eXAiOiJKV1QiLCJhbGciOiJSUzI1NiIs... [WSO2 Signed Token]
    Host: localhost:8280
    Accept: */*
    ```

#### 2. Kong Gateway Processing (Lua Plugin)
*   **Phase**: [access](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L87)
*   **Actions**:
    1.  Extracts JWT from `Authorization`. Decodes header, payload, and signature via [verify_jwt](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L23).
    2.  Verifies token expiration (`exp`) and scope permissions (`orders:read`).
    3.  Extracts subject claim: `client_id = "external-client"`.
    4.  Calculates Southbound Token: `base64(hmac_sha256("mife-sb-secret-key", "external-client:current_minute"))`.
    5.  Adds transport headers `X-SB-Auth-Token` and `X-SB-Client-Id`.
    6.  Strips original `Authorization` header.

#### 3. Southbound Request (Gateway to Backend)
*   **Method & URL**: `GET http://mock-backend:8080/sb/orders?pageStart=0&pageSize=20` (processed by [getOrders](file:///Users/shovon/Office/Projects/mife-poc/mock-backend/src/main/java/com/mife/mock/controller/MockOrderController.java#L40) in [MockOrderController.java](file:///Users/shovon/Office/Projects/mife-poc/mock-backend/src/main/java/com/mife/mock/controller/MockOrderController.java))
*   **Headers**:
    ```http
    X-SB-Auth-Token: SB-TOKEN-ZXh0ZXJuYWwtY2xpZW50Om1pZmUtc2Itc2VjcmV0LWtleQ==
    X-SB-Client-Id: external-client
    X-SB-Source-System: MIFE-KONG-GATEWAY
    X-SB-Gateway: MIFE-Kong-Gateway
    X-SB-Timestamp: 2026-06-20T10:48:49Z
    X-Correlation-ID: CORR-715699
    ```

#### 4. Southbound Response (Backend to Gateway)
*   **Status**: `200 OK`
*   **Body**: JSON list of orders including sensitive internal fields (e.g. `internalNotes`, `costPrice`).

#### 5. Northbound Response (Gateway to Client)
*   **Status**: `200 OK`
*   **Body**: JSON list of orders (with sensitive internal fields stripped for external profile via [body_filter](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L447)).
<!-- slide -->
## Test 02: Header Alignment (Req 2)
### Scenario: Map/Add/Strip Headers
Gateway must map request-level tracking headers (`X-Request-ID` $\to$ `X-SB-Request-Id`), generate or preserve `X-Correlation-ID`, inject gateway metadata (`X-SB-Timestamp`, `X-SB-Gateway`), and strip prohibited headers like `Cookie`.

```mermaid
sequenceDiagram
    autonumber
    Client->>Kong Gateway: GET /external/v1/orders (X-Request-ID, Cookie)
    Note over Kong Gateway: Header Alignment:<br/>1. Generate X-Correlation-ID if missing<br/>2. Map X-Request-ID to X-SB-Request-Id<br/>3. Strip Cookie
    Kong Gateway->>Mock Backend: GET /sb/orders (X-SB-*, X-Correlation-ID)
    Mock Backend-->>Kong Gateway: HTTP 200 (JSON Orders)
    Kong Gateway-->>Client: HTTP 200 (JSON Orders)
```

#### 1. Northbound Request (Client to Gateway)
*   **Method & URL**: `GET http://localhost:8280/external/v1/orders`
*   **Headers**:
    ```http
    Authorization: Bearer <JWT_TOKEN>
    X-Request-ID: test-request-12345
    X-Client-Name: MyClientApp
    X-Correlation-ID: test-correlation-9999
    Cookie: session_id=abcde12345
    ```

#### 2. Kong Gateway Processing (Lua Plugin)
*   **Phase**: [access](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L87)
*   **Actions**:
    1.  Reads `X-Correlation-ID` and preserves it (if missing, generates a unique correlation ID).
    2.  Maps `X-Request-ID` to `X-SB-Request-Id`.
    3.  Maps `X-Client-Name` to `X-SB-Source-System`.
    4.  Generates `X-SB-Timestamp` containing the current ISO-8601 timestamp.
    5.  Injects `X-SB-Gateway = "MIFE-Kong-Gateway"`.
    6.  Strips `Cookie` to prevent downstream leakage.

#### 3. Southbound Request (Gateway to Backend)
*   **Method & URL**: `GET http://mock-backend:8080/sb/orders?pageStart=0&pageSize=20` (processed by [getOrders](file:///Users/shovon/Office/Projects/mife-poc/mock-backend/src/main/java/com/mife/mock/controller/MockOrderController.java#L40))
*   **Headers**:
    ```http
    X-Correlation-ID: test-correlation-9999
    X-SB-Request-Id: test-request-12345
    X-SB-Source-System: MyClientApp
    X-SB-Timestamp: 2026-06-20T10:48:49Z
    X-SB-Gateway: MIFE-Kong-Gateway
    X-SB-Auth-Token: <SB_TOKEN>
    (Cookie header is ABSENT)
    ```

#### 4. Southbound Response & Northbound Response
*   **Status**: `200 OK`
*   **Verification**: Mock Backend logs confirm that only aligned headers are received, and `Cookie` is absent.
<!-- slide -->
## Test 03: Parameter Alignment (Req 3)
### Scenario: Query Mappings & Paging Defaults
Client calls endpoints with query parameters. The gateway must map parameter names (e.g. `limit` $\to$ `pageSize`), translate values (e.g. status `active` $\to$ `ACTIVE`), apply default values if missing (`limit` defaulting to `20`), and rewrite parameters to path variables.

```mermaid
sequenceDiagram
    autonumber
    Client->>Kong Gateway: GET /external/v1/orders?orderId=ORD-001&status=active
    Note over Kong Gateway: Parameter Alignment:<br/>1. Path rewrite: query orderId -> /sb/orders/ORD-001<br/>2. Value map: active -> ACTIVE
    Kong Gateway->>Mock Backend: GET /sb/orders/ORD-001 (Path rewritten)
    Mock Backend-->>Kong Gateway: HTTP 200 (JSON Single Order)
    Kong Gateway-->>Client: HTTP 200 (JSON Single Order)
```

#### 1. Northbound Request (Client to Gateway)
*   **Method & URL**: `GET http://localhost:8280/external/v1/orders?orderId=ORD-002`
*   **Headers**: `Authorization: Bearer <JWT_TOKEN>`

#### 2. Kong Gateway Processing (Lua Plugin)
*   **Phase**: [access](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L87)
*   **Actions**:
    1.  Parses query parameters: `orderId=ORD-002`.
    2.  **Path Rewrite**: Detects `orderId` parameter and rewrites the upstream URI to `/sb/orders/ORD-002`.
    3.  **Value Translation**: If `status=active` was sent, maps it to `status=ACTIVE`.
    4.  **Paging Defaults**: Applies `pageSize = 20` and `pageStart = 0` as defaults if `limit` and `offset` are omitted.

#### 3. Southbound Request (Gateway to Backend)
*   **Method & URL**: `GET http://mock-backend:8080/sb/orders/ORD-002` (Rewritten path)

#### 4. Southbound Response & Northbound Response
*   **Status**: `200 OK`
*   **Body**: JSON representing order `ORD-002`.
<!-- slide -->
## Test 04: Rate Limiting (Req 4 & 12)
### Scenario: 11 Requests to External API (Limit: 10/min)
Client sends 11 rapid requests to the external orders API. The gateway must allow the first 10 requests and reject the 11th request with `HTTP 429 Too Many Requests`.

```mermaid
sequenceDiagram
    autonumber
    loop Request 1 to 10
        Client->>Kong Gateway: GET /external/v1/orders (Bearer JWT)
        Note over Kong Gateway: Rate Limit Check:<br/>Counter <= 10
        Kong Gateway->>Mock Backend: GET /sb/orders
        Mock Backend-->>Kong Gateway: HTTP 200 OK
        Kong Gateway-->>Client: HTTP 200 OK
    end
    Client->>Kong Gateway: Request 11 (Bearer JWT)
    Note over Kong Gateway: Rate Limit Check:<br/>Counter > 10 (Breach)
    Kong Gateway-->>Client: HTTP 429 Too Many Requests
```

#### 1. Kong Gateway Processing (Lua Plugin)
*   **Phase**: [access](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L87)
*   **Actions**:
    1.  Decodes JWT and extracts client identity: `rate-limit-client`.
    2.  Checks the rate limit counter key `rate_limit:rate-limit-client:external:current_window` in the shared memory zone `ngx.shared.kong`.
    3.  For requests 1-10: Counter is incremented, and request is allowed.
    4.  For request 11: Counter exceeds the configured threshold of `10`. Gateway rejects the request with HTTP status `429`.

#### 2. Northbound Response (Gateway to Client for Request 11)
*   **Status**: `429 Too Many Requests`
*   **Body**:
    ```json
    {"error": "RATE_LIMITED", "message": "Rate limit exceeded. Max 10 requests per minute."}
    ```
<!-- slide -->
## Test 05: Southbound Protection (Req 5 & 6)
### Scenario: Southbound Bulkhead (Concurrency Limit: 3)
Gateway protects the backend from overload using a bulkhead concurrency limit of 3 concurrent requests for external endpoints.

```mermaid
sequenceDiagram
    autonumber
    par Thread 1 to 3
        Client->>Kong Gateway: GET /external/v1/orders (Bearer JWT)
        Note over Kong Gateway: Concurrency Check:<br/>Active Connections <= 3
        Kong Gateway->>Mock Backend: GET /sb/orders (Processing...)
    and Thread 4
        Client->>Kong Gateway: GET /external/v1/orders (Bearer JWT)
        Note over Kong Gateway: Concurrency Check:<br/>Active Connections > 3 (Overload)
        Kong Gateway-->>Client: HTTP 503 Service Unavailable
    end
    Mock Backend-->>Kong Gateway: HTTP 200 OK (Completing threads 1-3)
    Kong Gateway-->>Client: HTTP 200 OK (Completing threads 1-3)
```

#### 1. Kong Gateway Processing (Lua Plugin)
*   **Phase**: [access](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L87)
*   **Actions**:
    1.  Checks active connections counter `mife_concurrency:external` in `ngx.shared.kong`.
    2.  For requests 1-3: Increments the counter and routes requests upstream.
    3.  For request 4: Counter reaches the maximum threshold of `3`. Gateway rejects the request immediately with HTTP status `503`.
*   **Phase**: [log](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L531)
    1.  When upstream requests 1-3 finish, the plugin decrements the `mife_concurrency:external` counter.

#### 2. Northbound Response (Gateway to Client for Request 4)
*   **Status**: `503 Service Unavailable`
*   **Body**:
    ```json
    {"error": "SB_OVERLOADED", "message": "Southbound system is at capacity. Request rejected."}
    ```
<!-- slide -->
## Test 06: Queue Behavior & Limit (Req 7 & 8)
### Scenario: Asynchronous Queue Processing
Client sends a POST request to `/external/v1/bulk-orders`. The gateway must immediately accept the request (returning `HTTP 202 Accepted`) and process the payload asynchronously via a background worker thread. When the queue exceeds its capacity of 5, excess requests must be rejected with `HTTP 503`.

```mermaid
sequenceDiagram
    autonumber
    Client->>Kong Gateway: POST /external/v1/bulk-orders (Bearer JWT)
    Note over Kong Gateway: Queue Check:<br/>Queue Size < 5
    Note over Kong Gateway: Enqueue request in ngx.shared.kong<br/>Start background timer worker
    Kong Gateway-->>Client: HTTP 202 Accepted (queueId: Q-12345)
    
    Note over Kong Gateway: Background Worker runs:
    Kong Gateway->>Mock Backend: POST /sb/orders (X-SB-Auth-Token, etc.)
    Mock Backend-->>Kong Gateway: HTTP 201 Created
```

#### 1. Kong Gateway Processing (Lua Plugin)
*   **Phase**: [access](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L87)
*   **Actions**:
    1.  Checks queue size in `ngx.shared.kong`. If less than 5, encodes the request payload and headers into JSON.
    2.  Pushes the item onto the queue list in shared memory.
    3.  Spawns a background execution loop using `ngx.timer.at` (if not already running).
    4.  Bypasses upstream routing and exits immediately with `202 Accepted`.

#### 2. Background Worker Processing
*   **Actions**:
    1.  Wakes up periodically, pops an item from the queue head, and creates an HTTP client (`resty.http`).
    2.  Makes an asynchronous `POST` call to `http://mock-backend:8080/sb/orders` with the enqueued body and aligned headers.
    3.  Increments the queue head index upon successful delivery.

#### 3. Northbound Response (Gateway to Client)
*   **Status**: `202 Accepted`
*   **Body**:
    ```json
    {
      "status": "QUEUED",
      "message": "Request queued for processing",
      "queueId": "Q-836671",
      "queueSize": 1,
      "queueCapacity": 5
    }
    ```
<!-- slide -->
## Test 07: Authentication per API & Scopes (Req 9)
### Scenario: Token & Scope Verification
Enforces OAuth2 token validity and scopes per route (e.g. `orders:read` vs `orders:write`).

```mermaid
sequenceDiagram
    autonumber
    Client->>Kong Gateway: POST /external/v1/orders (Bearer JWT with scope orders:read)
    Note over Kong Gateway: Auth Verification:<br/>Required scope: orders:write<br/>Client scope: orders:read (Mismatch!)
    Kong Gateway-->>Client: HTTP 403 Forbidden
```

#### 1. Kong Gateway Processing (Lua Plugin)
*   **Phase**: [access](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L87)
*   **Actions**:
    1.  Verifies the presence and validity of the Bearer JWT token.
    2.  Retrieves scopes from `payload.scope`.
    3.  Validates if the user's scope matches the endpoint's requirements:
        - `GET /orders` $\to$ requires `orders:read`
        - `POST /orders` $\to$ requires `orders:write`
    4.  If mismatch occurs, exits immediately with HTTP status `403`.

#### 2. Northbound Response (Gateway to Client)
*   **Status**: `403 Forbidden`
*   **Body**:
    ```json
    {"error": "FORBIDDEN", "message": "Missing required scope: orders:write"}
    ```
<!-- slide -->
## Test 08: SOAP to REST Transformation (Req 10)
### Scenario: XML SOAP Body rewritten to REST JSON Request
Client sends a SOAP XML request to retrieve an order. The gateway translates it into a REST JSON request, calls the REST backend, and translates the REST JSON response back into a SOAP XML response envelope.

```mermaid
sequenceDiagram
    autonumber
    Client->>Kong Gateway: POST /external/v1/soap/orders (SOAP XML payload)
    Note over Kong Gateway: access phase:<br/>1. Extract orderId from SOAP XML body<br/>2. Rewrite method to GET and path to /sb/orders/{id}
    Kong Gateway->>Mock Backend: GET /sb/orders/ORD-001 (REST Call)
    Mock Backend-->>Kong Gateway: HTTP 200 OK (REST JSON Response)
    Note over Kong Gateway: body_filter phase:<br/>Decode JSON and construct SOAP Envelope
    Kong Gateway-->>Client: HTTP 200 OK (SOAP XML Response)
```

#### 1. Northbound Request (Client to Gateway)
*   **Method & URL**: `POST http://localhost:8280/external/v1/soap/orders`
*   **Body**:
    ```xml
    <soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ord="http://mife.com/orders">
      <soapenv:Body>
        <ord:GetOrder>
          <ord:orderId>ORD-001</ord:orderId>
        </ord:GetOrder>
      </soapenv:Body>
    </soapenv:Envelope>
    ```

#### 2. Kong Gateway Access Phase
*   **Actions**:
    1.  Extracts `<ord:orderId>ORD-001</ord:orderId>` from raw request body via pattern matching.
    2.  Changes request method to `GET` and upstream path to `/sb/orders/ORD-001`.
    3.  Sets `ngx.ctx.soap_to_rest = true` flag.

#### 3. Southbound Request (Gateway to Backend)
*   **Method & URL**: `GET http://mock-backend:8080/sb/orders/ORD-001` (handled by [getOrders](file:///Users/shovon/Office/Projects/mife-poc/mock-backend/src/main/java/com/mife/mock/controller/MockOrderController.java#L40))

#### 4. Southbound Response (Backend to Gateway)
*   **Body**: REST JSON representing order `ORD-001`.

#### 5. Kong Gateway Body Filter Phase
*   **Actions**:
    1.  Detects `soap_to_rest` flag. Decodes JSON response.
    2.  Builds XML SOAP envelope enclosing the order fields (`orderId`, `customerName`, `product`, `amount`, `status`, `createdAt`) inside [body_filter](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L447).
    3.  Rewrites Content-Type header to `text/xml` inside [header_filter](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L426).

#### 6. Northbound Response (Gateway to Client)
*   **Body**:
    ```xml
    <soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ord="http://mife.com/orders">
      <soapenv:Header/>
      <soapenv:Body>
        <ord:GetOrderResponse>
          <ord:orderId>ORD-001</ord:orderId>
          <ord:customerName>Alice Johnson</ord:customerName>
          ...
        </ord:GetOrderResponse>
      </soapenv:Body>
    </soapenv:Envelope>
    ```
<!-- slide -->
## Test 09: REST to SOAP Transformation (Req 11)
### Scenario: JSON Payload translated to SOAP XML Request
Client sends a REST JSON payment request. The gateway translates it into an XML SOAP body, calls the SOAP backend payment service, and translates the SOAP XML response envelope back into a REST JSON payload.

```mermaid
sequenceDiagram
    autonumber
    Client->>Kong Gateway: POST /external/v1/payments (JSON Payload)
    Note over Kong Gateway: access phase:<br/>1. Parse JSON fields (amount, currency, etc.)<br/>2. Build XML SOAP envelope<br/>3. Set Content-Type to text/xml
    Kong Gateway->>Mock Backend: POST /sb/soap/payments (SOAP XML Call)
    Mock Backend-->>Kong Gateway: HTTP 200 OK (SOAP XML Response)
    Note over Kong Gateway: body_filter phase:<br/>Extract fields from SOAP response and build JSON
    Kong Gateway-->>Client: HTTP 200 OK (JSON Response)
```

#### 1. Northbound Request (Client to Gateway)
*   **Method & URL**: `POST http://localhost:8280/external/v1/payments`
*   **Body**:
    ```json
    {"orderId":"ORD-001","amount":"99.99","currency":"usd","description":"Payment for order"}
    ```

#### 2. Kong Gateway Access Phase
*   **Actions**:
    1.  Decodes the JSON body. Formats `amount` to two decimal places (`99.99`) and converts `currency` to uppercase (`USD`).
    2.  Builds the XML SOAP Envelope (`<pay:ProcessPayment>`).
    3.  Sets the HTTP method to `POST` and path to `/sb/soap/payments`.
    4.  Changes headers to `Content-Type: text/xml` and `SOAPAction: "ProcessPayment"`.
    5.  Sets `ngx.ctx.rest_to_soap = true` flag.

#### 3. Southbound Request (Gateway to Backend)
*   **Method & URL**: `POST http://mock-backend:8080/sb/soap/payments` (processed by [processPayment](file:///Users/shovon/Office/Projects/mife-poc/mock-backend/src/main/java/com/mife/mock/controller/MockSoapPaymentController.java#L25) in [MockSoapPaymentController.java](file:///Users/shovon/Office/Projects/mife-poc/mock-backend/src/main/java/com/mife/mock/controller/MockSoapPaymentController.java))
*   **Body**: SOAP XML Envelope payload.

#### 4. Southbound Response (Backend to Gateway)
*   **Body**: SOAP XML ProcessPaymentResponse payload.

#### 5. Kong Gateway Body Filter Phase
*   **Actions**:
    1.  Detects `rest_to_soap` flag.
    2.  Extracts `<pay:transactionId>`, `<pay:status>`, and `<pay:message>` values from the SOAP XML body via pattern matching inside [body_filter](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L447).
    3.  Encodes these parameters into a clean JSON response payload.
    4.  Sets Content-Type header to `application/json` inside [header_filter](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L426).

#### 6. Northbound Response (Gateway to Client)
*   **Body**:
    ```json
    {
      "transactionId": "TXN-88de107a-bc4c-4f67-8ebc-ffb8c481cd46",
      "status": "SUCCESS",
      "message": "Payment processed for order ORD-001, amount 99.99 USD"
    }
    ```
<!-- slide -->
## Test 10: Internal & External Separation (Req 12)
### Scenario: Strip sensitive internal fields for External Client
Gateway recursively filters out internal fields (`internalNotes`, `costPrice`, `supplierCode`, `internalId`, `debugInfo`, `auditTrail`, `creditLimit`) and response headers (`X-SB-Internal-Trace`, `X-SB-Debug`) for external client requests, while allowing them for internal client requests.

```mermaid
sequenceDiagram
    autonumber
    Client->>Kong Gateway: GET /external/v1/orders (External Profile)
    Kong Gateway->>Mock Backend: GET /sb/orders
    Mock Backend-->>Kong Gateway: HTTP 200 (JSON + internal fields)
    Note over Kong Gateway: body_filter phase:<br/>Detects external service profile<br/>Recursively removes internal fields from JSON body
    Kong Gateway-->>Client: HTTP 200 (Clean JSON)
```

#### 1. Kong Gateway Processing (Lua Plugin)
*   **Phase**: [body_filter](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L447)
*   **Actions**:
    1.  Detects that the request matches an external route (e.g. `/external/v1/orders`).
    2.  Decodes the response body JSON.
    3.  Traverses the response structure recursively and strips prohibited fields.
    4.  Re-encodes the clean structure back to JSON.
*   **Phase**: [header_filter](file:///Users/shovon/Office/Projects/mife-poc/kong-resources/plugins/mife-mediation/handler.lua#L426)
    1.  Strips headers `X-SB-Internal-Trace` and `X-SB-Debug`.
```
````
