# API Call Journeys: Kong vs. WSO2 Micro Integrator
## End-to-End Execution Flow for All 10 Integration Tests

This document traces the complete request-response journey of every API call made in the integration tests. It compares the behavior of the **Kong Gateway** (running Lua mediation plugins in Docker) and the **WSO2 Simulated Gateway** (running Java Class Mediators in local JVM mode) across all 10 test suites.

---

## Technical Legend & Common Mechanics

### Gateway Ports
- **Kong Gateway (Docker Mode)**: Port `8280`
- **WSO2 Gateway (Local JVM Mode)**: Port `8280` (simulated via Spring Boot `mife-gateway`)
- **Mock Southbound Backend**: Port `8080` (in Docker or host JVM depending on active mode)

### Aligned Token Secret Key
Both gateways use the secret key `mife-sb-secret-key` to generate the deterministic HMAC-SHA256 southbound authorization token.

---

```carousel
## Test 01: Token Alignment (Req 1)
### Scenario: Valid Bearer JWT Token
Client sends a request with a valid Bearer JWT. The gateway must validate it, strip it, and generate a deterministic `X-SB-Auth-Token` and `X-SB-Client-Id` header for the Southbound (SB) call.

```mermaid
sequenceDiagram
    autonumber
    Client->>Gateway: GET /external/v1/orders (Auth: Bearer JWT)
    Note over Gateway: Token Alignment:<br/>1. Decode & Verify JWT<br/>2. Extract sub claim ('external-client')<br/>3. Generate SB-Auth-Token
    Gateway->>Backend: GET /sb/orders (X-SB-Auth-Token, X-SB-Client-Id)
    Backend-->>Gateway: HTTP 200 (JSON Orders)
    Gateway-->>Client: HTTP 200 (JSON Orders)
```

#### 1. Northbound Request (Client to Gateway)
*   **Method & URL**: `GET http://localhost:8280/external/v1/orders`
*   **Headers**:
    ```http
    Authorization: Bearer eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJleHRlcm5hbC1jbGllbnQiLCJzY29wZSI6Im9yZGVyczpyZWFkIG9yZGVyczp3cml0ZSBjdXN0b21lcnM6cmVhZCBwYXltZW50czp3cml0ZSIsImV4cCI6MTc4MTkwNDQ3MX0.QxgD10LDaurMXsGwsQz4p_i95rOhWT9SjJbOhLXbAnE
    Host: localhost:8280
    Accept: */*
    ```

#### 2. Kong Gateway Processing (Lua Plugin)
*   **Phase**: `access`
*   **Actions**:
    1.  Extracts JWT from `Authorization`. Decodes header, payload, and signature.
    2.  Verifies signature using the 32-byte HMAC secret.
    3.  Checks expiration (`exp`) and scope permissions (`orders:read`).
    4.  Extracts subject claim: `client_id = "external-client"`.
    5.  Calculates Southbound Token: `base64(hmac_sha256("mife-sb-secret-key", "external-client:current_minute"))`.
    6.  Adds transport headers `X-SB-Auth-Token` and `X-SB-Client-Id`.
    7.  Strips original `Authorization` header.

#### 3. WSO2 Gateway Processing (Java Mediators)
*   **Phase**: `GatewayPolicyFilter` & `TokenAlignmentMediator`
*   **Actions**:
    1.  `GatewayPolicyFilter` intercepts the request and verifies JWT presence and signature.
    2.  Extracts claim `sub: external-client` and passes request to execution.
    3.  `TokenAlignmentMediator` calculates the deterministic HMAC token:
        `sbToken = "SB-TOKEN-" + Base64(sub + ":" + "mife-sb-secret-key")`.
    4.  Sets `X-SB-Auth-Token` and `X-SB-Client-Id` on the Message Context transport headers.
    5.  Explicitly removes the `Authorization` header.

#### 4. Southbound Request (Gateway to Backend)
*   **Method & URL**: `GET http://localhost:8080/sb/orders?pageStart=0&pageSize=20`
*   **Headers**:
    ```http
    X-SB-Auth-Token: SB-TOKEN-ZXh0ZXJuYWwtY2xpZW50Om1pZmUtc2Itc2VjcmV0LWtleQ==
    X-SB-Client-Id: external-client
    X-SB-Source-System: MIFE-GATEWAY
    X-SB-Gateway: MIFE-Spring-Gateway (or MIFE-Kong-Gateway)
    X-SB-Timestamp: 2026-06-20T02:26:14.288Z
    X-Correlation-ID: c9d8540c-294c-47bc-ba92-d396782ff77a
    Content-Type: application/json
    ```

#### 5. Southbound Response (Backend to Gateway)
*   **Status**: `200 OK`
*   **Body**: JSON list of orders including sensitive internal fields (e.g. `internalNotes`, `costPrice`).

#### 6. Northbound Response (Gateway to Client)
*   **Status**: `200 OK`
*   **Body**: JSON list of orders (with sensitive internal fields stripped for external profile).
<!-- slide -->
## Test 02: Header Alignment (Req 2)
### Scenario: Map/Add/Strip Headers
Gateway must map request-level tracking headers (`X-Request-ID` $\to$ `X-SB-Request-Id`), generate or preserve `X-Correlation-ID`, inject gateway metadata (`X-SB-Timestamp`, `X-SB-Gateway`), and strip prohibited headers like `Cookie`.

```mermaid
sequenceDiagram
    autonumber
    Client->>Gateway: GET /external/v1/orders (X-Request-ID, Cookie)
    Note over Gateway: Header Alignment:<br/>1. Generate X-Correlation-ID if missing<br/>2. Map X-Request-ID to X-SB-Request-Id<br/>3. Strip Cookie
    Gateway->>Backend: GET /sb/orders (X-SB-*, X-Correlation-ID)
    Backend-->>Gateway: HTTP 200 (JSON Orders)
    Gateway-->>Client: HTTP 200 (JSON Orders)
```

#### 1. Northbound Request (Client to Gateway)
*   **Method & URL**: `GET http://localhost:8280/external/v1/orders`
*   **Headers**:
    ```http
    Authorization: Bearer <EXTERNAL_TOKEN>
    X-Request-ID: test-request-12345
    X-Client-Name: MyClientApp
    X-Correlation-ID: test-correlation-9999
    Cookie: session_id=abcde12345
    ```

#### 2. Kong Gateway Processing (Lua Plugin)
*   **Phase**: `access`
*   **Actions**:
    1.  Reads `X-Correlation-ID`. Since it is present, it is preserved. If missing, it generates a new UUID.
    2.  Reads `X-Request-ID` and maps it to the outgoing header `X-SB-Request-Id`.
    3.  Reads `X-Client-Name` and maps it to `X-SB-Source-System`.
    4.  Generates `X-SB-Timestamp` containing the ISO-8601 current timestamp.
    5.  Injects `X-SB-Gateway = "MIFE-Kong-Gateway"`.
    6.  Deletes the `Cookie` header from the request headers table before proxying.

#### 3. WSO2 Gateway Processing (Java Mediators)
*   **Phase**: `HeaderAlignmentMediator` (inside `mife-gateway` sequence)
*   **Actions**:
    1.  Preserves `X-Correlation-ID` from the HTTP transport header map.
    2.  Reads `x-request-id` and sets `X-SB-Request-Id` to its value.
    3.  Reads `x-client-name` and sets `X-SB-Source-System` to its value.
    4.  Appends current system time formatted in ISO-8601 to `X-SB-Timestamp`.
    5.  Sets `X-SB-Gateway = "MIFE-Spring-Gateway"`.
    6.  Removes `Cookie` from the request transport header map.

#### 4. Southbound Request (Gateway to Backend)
*   **Method & URL**: `GET http://localhost:8080/sb/orders?pageStart=0&pageSize=20`
*   **Headers**:
    ```http
    X-Correlation-ID: test-correlation-9999
    X-SB-Request-Id: test-request-12345
    X-SB-Source-System: MyClientApp
    X-SB-Timestamp: 2026-06-20T02:26:14.500Z
    X-SB-Gateway: MIFE-Spring-Gateway (or MIFE-Kong-Gateway)
    X-SB-Auth-Token: <SB_TOKEN>
    (Cookie header is ABSENT)
    ```

#### 5. Southbound Response & Northbound Response
*   **Status**: `200 OK`
*   **Verification**: Backend logs verify that only aligned headers are received, and `Cookie` is absent.
<!-- slide -->
## Test 03: Parameter Alignment (Req 3)
### Scenario: Query Mappings & Paging Defaults
Client calls endpoints with query parameters. The gateway must map parameter names (e.g. `limit` $\to$ `pageSize`), translate values (e.g. status `active` $\to$ `ACTIVE_STATUS`), apply default values if missing (`limit` defaulting to `20`), and rewrite parameters to path variables.

```mermaid
sequenceDiagram
    autonumber
    Client->>Gateway: GET /external/v1/orders?orderId=ORD-001&status=active
    Note over Gateway: Parameter Alignment:<br/>1. Path rewrite: query orderId -> /sb/orders/ORD-001<br/>2. Value map: active -> ACTIVE
    Gateway->>Backend: GET /sb/orders/ORD-001 (Path rewritten)
    Backend-->>Gateway: HTTP 200 (JSON Single Order)
    Gateway-->>Client: HTTP 200 (JSON Single Order)
```

#### 1. Northbound Request (Client to Gateway)
*   **Method & URL**: `GET http://localhost:8280/external/v1/orders?orderId=ORD-001&status=active`
*   **Headers**: `Authorization: Bearer <EXTERNAL_TOKEN>`

#### 2. Kong Gateway Processing (Lua Plugin)
*   **Phase**: `access`
*   **Actions**:
    1.  Parses the query parameters: `orderId` and `status`.
    2.  **Path Rewrite**: Since `orderId` is present, it rewrites the upstream path to `/sb/orders/ORD-001`.
    3.  **Value Translation**: Translates `status=active` to `status=ACTIVE`.
    4.  **Paging Defaults**: Applies `pageSize = 20` and `pageStart = 0` as defaults if `limit` and `offset` query parameters are omitted.

#### 3. WSO2 Gateway Processing (Java Mediators)
*   **Phase**: `ParameterAlignmentMediator` (simulated in `ExternalOrderController`)
*   **Actions**:
    1.  Detects `orderId` query parameter inside the Spring Controller.
    2.  Forwards the request to `/sb/orders/{orderId}` directly instead of the base `/sb/orders` path.
    3.  Translates query parameter `status` value `active` $\to$ `ACTIVE`.
    4.  If `limit` is missing, injects `pageSize = 20`. If `offset` is missing, injects `pageStart = 0`.

#### 4. Southbound Request (Gateway to Backend)
*   **Method & URL**: `GET http://localhost:8080/sb/orders/ORD-001` (Note the path parameter rewrite)
*   **Headers**: Aligned headers.

#### 5. Southbound Response (Backend to Gateway)
*   **Status**: `200 OK`
*   **Body**: JSON representing order `ORD-001`.

#### 6. Northbound Response (Gateway to Client)
*   **Status**: `200 OK`
*   **Body**: JSON representing order `ORD-001`.
<!-- slide -->
## Test 04: Rate Limiting (Req 4 & 12)
### Scenario: 11 Requests to External API (Limit: 10/min)
Client sends 11 rapid requests to the external orders API. The gateway must allow the first 10 requests and reject the 11th request with `HTTP 429 Too Many Requests`.

```mermaid
sequenceDiagram
    autonumber
    Loop Requests 1 to 10
        Client->>Gateway: GET /external/v1/orders (Auth: Bearer RATE_LIMIT_TOKEN)
        Gateway->>Backend: Forward GET /sb/orders
        Backend-->>Gateway: HTTP 200 OK
        Gateway-->>Client: HTTP 200 OK
    end
    Client->>Gateway: Request 11 (within same minute)
    Note over Gateway: Rate Limiter:<br/>Token bucket empty!
    Gateway-->>Client: HTTP 429 Too Many Requests
```

#### 1. Northbound Requests (Client to Gateway)
*   **Method & URL**: `GET http://localhost:8280/external/v1/orders` (sent 11 times in rapid succession)
*   **Headers**: `Authorization: Bearer <RATE_LIMIT_TOKEN>` (issued for client `rate-limit-client`)

#### 2. Kong Gateway Processing (Lua Plugin)
*   **Phase**: `access`
*   **Actions**:
    1.  Looks up rate limiting key: `rate_limit:rate-limit-client:external:<minute_timestamp>`.
    2.  Retrieves request count from shared memory `ngx.shared.kong`.
    3.  For requests 1 to 10: Increments count and allows request to proceed.
    4.  For request 11: Detects count $\ge 10$ (the threshold limit).
    5.  Stops execution and terminates the request immediately by calling `kong.response.exit(429, ...)` returning JSON error response.

#### 3. WSO2 Gateway Processing (Java Mediators)
*   **Phase**: `GatewayPolicyFilter` (simulating `RateLimitMediator`)
*   **Actions**:
    1.  Retrieves `rateLimitBuckets` map using key `external:rate-limit-client`.
    2.  Creates or retrieves the `TokenBucket` instance with capacity 10 and refill window of 60 seconds.
    3.  Calls `bucket.tryConsume()`.
    4.  For requests 1 to 10: `tryConsume()` returns `true`, decrementing the token count.
    5.  For request 11: `tryConsume()` returns `false` (no tokens left).
    6.  Rejects request by calling `sendError(response, HttpStatus.TOO_MANY_REQUESTS, ...)`.

#### 4. Southbound Request / Response (For Request 11)
*   **Actions**: Upstream server is **never contacted**; the gateway intercepts and rejects the request at the entry boundary.

#### 5. Northbound Response (Gateway to Client for Request 11)
*   **Status**: `429 Too Many Requests`
*   **Body**:
    ```json
    {
      "error": "RATE_LIMIT_EXCEEDED",
      "message": "Rate limit exceeded. Maximum 10 requests per minute.",
      "code": 429
    }
    ```
<!-- slide -->
## Test 05: Southbound Protection - Bulkhead (Req 5 & 6)
### Scenario: 6 Concurrent Requests (Limit: 3)
Client launches 6 asynchronous requests concurrently. The gateway bulkhead must restrict concurrent connections to the backend to a maximum of 3, allowing 3 to succeed and rejecting 3 immediately with `HTTP 503 Service Unavailable`.

```mermaid
sequenceDiagram
    autonumber
    par Thread 1 to 3
        Client->>Gateway: GET /external/v1/orders
        Note over Gateway: Bulkhead: Acquire connection permit (Permits: 3 -> 0)
        Gateway->>Backend: GET /sb/orders (Processing...)
    and Thread 4 to 6
        Client->>Gateway: GET /external/v1/orders
        Note over Gateway: Bulkhead: Acquire fails (No permits!)
        Gateway-->>Client: HTTP 503 Service Unavailable
    end
    Backend-->>Gateway: Response from Threads 1 to 3
    Note over Gateway: Bulkhead: Release permit (Permits: 0 -> 3)
    Gateway-->>Client: HTTP 200 OK
```

#### 1. Northbound Request (Client to Gateway)
*   **Method & URL**: `GET http://localhost:8280/external/v1/orders` (6 parallel request curls)
*   **Headers**: `Authorization: Bearer <EXTERNAL_TOKEN>`

#### 2. Kong Gateway Processing (Lua Plugin)
*   **Phase**: `access` $\to$ `log`
*   **Actions**:
    1.  `access` phase: Increments shared memory key `bulkhead:/external/v1/orders`.
    2.  For first 3 requests: Count is $\le 3$. Permitted to proceed.
    3.  For remaining 3 requests: Count exceeds 3. Immediately rejected with `503 Service Unavailable`.
    4.  `log` phase: When the 3 successful requests complete, the plugin decrements the shared memory key `bulkhead:/external/v1/orders` back to 0.

#### 3. WSO2 Gateway Processing (Java Mediators)
*   **Phase**: `GatewayPolicyFilter` (simulating `SbProtectionMediator`)
*   **Actions**:
    1.  Looks up bulkhead semaphore for `/external/v1/orders` (initialized with 3 permits).
    2.  Calls `sem.tryAcquire()`.
    3.  For first 3 requests: Permits are successfully acquired. Requests are forwarded to filter chain.
    4.  For remaining 3 requests: `tryAcquire()` returns false. Returns `503 Service Unavailable`.
    5.  Once the successful request threads finish processing, the `finally` block executes `sem.release()`.

#### 4. Southbound Request (Gateway to Backend)
*   Only the 3 successful threads send requests to `GET http://localhost:8080/sb/orders`.

#### 5. Northbound Response (Gateway to Client)
*   **Successful requests**: `200 OK` (JSON Orders)
*   **Rejected requests**: `503 Service Unavailable`
    *   **Body**:
        ```json
        {
          "error": "SB_OVERLOADED",
          "message": "Southbound system is at capacity. Request rejected.",
          "code": 503
        }
        ```
<!-- slide -->
## Test 06: Queue Behavior & Limit (Req 7 & 8)
### Scenario: 8 Queue Requests (Capacity: 5)
Client sends requests to the bulk orders endpoint. Gateway must enqueue the first 5 requests (returning `HTTP 202 Accepted`) and reject any additional requests exceeding the queue capacity with `HTTP 503 Service Unavailable`.

```mermaid
sequenceDiagram
    autonumber
    Client->>Gateway: POST /external/v1/bulk-orders (Requests 1 to 5)
    Note over Gateway: Asynchronous Queue:<br/>1. Store payload in memory queue<br/>2. Return 202 Accepted
    Gateway-->>Client: HTTP 202 Accepted {"status":"QUEUED", "queueId":"..."}
    
    Client->>Gateway: POST /external/v1/bulk-orders (Request 6 - capacity exceeded)
    Note over Gateway: Queue capacity check:<br/>Queue Full (Max 5)
    Gateway-->>Client: HTTP 503 Service Unavailable
    
    Note over Gateway: Background Worker:<br/>Polls queue, forwards requests to mock backend
    Gateway->>Backend: POST /sb/orders (Processed in background)
```

#### 1. Northbound Request (Client to Gateway)
*   **Method & URL**: `POST http://localhost:8280/external/v1/bulk-orders`
*   **Body**: JSON representing order to create.
*   **Headers**: `Authorization: Bearer <EXTERNAL_TOKEN>`

#### 2. Kong Gateway Processing (Lua Plugin)
*   **Phase**: `access`
*   **Actions**:
    1.  Determines queue size: `tail - head + 1` from shared dictionary counters.
    2.  For requests 1 to 5: Enqueues request body and headers in `ngx.shared.kong` memory. Increments tail counter.
    3.  Spawns background loop handler (`ngx.timer.at`) to poll and drain queue.
    4.  Exits immediately with `202 Accepted` and `queueId`.
    5.  For request 6: Detects queue size $\ge 5$ (capacity threshold). Rejects request with `503 Service Unavailable`.

#### 3. WSO2 Gateway Processing (Java Mediators)
*   **Phase**: `GatewayPolicyFilter` & `SbProtectionMediator` (simulated in `ExternalBulkOrderController`)
*   **Actions**:
    1.  `ExternalBulkOrderController` keeps an in-memory `LinkedBlockingQueue` (capacity 5).
    2.  For requests 1 to 5: Offers request object to the queue.
    3.  A background `@Scheduled` thread polls from the queue every 1 second and executes REST calls to the mock backend.
    4.  Returns `202 Accepted` with a generated `queueId`.
    5.  For request 6: Queue is full, `queue.offer()` returns false.
    6.  Throws custom exception, handled by `GlobalExceptionHandler` returning `503 Service Unavailable`.

#### 4. Southbound Request (Gateway to Backend)
*   Executed asynchronously by the background task: `POST http://localhost:8080/sb/orders` (payload contains the queued bulk order).

#### 5. Northbound Response (Gateway to Client)
*   **Requests 1-5**: `202 Accepted`
    ```json
    {
      "status": "QUEUED",
      "message": "Bulk order request queued successfully",
      "queueId": "8f8ac39b-e85d-4f01-9a7c-dc92842fa88a"
    }
    ```
*   **Requests 6-8**: `503 Service Unavailable`
    ```json
    {
      "error": "QUEUE_FULL",
      "message": "Bulk order queue is at capacity. Please try again later.",
      "code": 503
    }
    ```
<!-- slide -->
## Test 07: Authentication per API & Scopes (Req 9)
### Scenario: Token with Invalid/Missing Scopes
Client tries to access a write endpoint (`POST /external/v1/orders`) using a token that only has read permissions (`orders:read`). Gateway must reject the request with `HTTP 403 Forbidden`.

```mermaid
sequenceDiagram
    autonumber
    Client->>Gateway: POST /external/v1/orders (Auth: Bearer LIMITED_TOKEN)
    Note over Gateway: Scope Checking:<br/>Endpoint requires 'orders:write'<br/>Token only has 'orders:read' -> REJECT
    Gateway-->>Client: HTTP 403 Forbidden
```

#### 1. Northbound Request (Client to Gateway)
*   **Method & URL**: `POST http://localhost:8280/external/v1/orders`
*   **Headers**: `Authorization: Bearer <LIMITED_TOKEN>` (contains scope `orders:read` only)
*   **Body**: `{"product": "API Test", "amount": 100}`

#### 2. Kong Gateway Processing (Lua Plugin)
*   **Phase**: `access`
*   **Actions**:
    1.  Validates JWT structure, expiry, and signature.
    2.  Parses scopes claim: `scope = "orders:read"`.
    3.  Identifies required scope for route: `POST /external/v1/orders` requires `orders:write`.
    4.  Finds that required scope is missing.
    5.  Stops request propagation and returns `403 Forbidden`.

#### 3. WSO2 Gateway Processing (Java Mediators)
*   **Phase**: `GatewayPolicyFilter`
*   **Actions**:
    1.  Validates and parses the JWT token claims.
    2.  Retrieves required scope for request URL/Method combination: `orders:write`.
    3.  Validates if the token's scope claim contains the required scope.
    4.  Since it only has `orders:read`, it halts the filter chain and calls `sendError(response, HttpStatus.FORBIDDEN, "FORBIDDEN", ...)`.

#### 4. Upstream Request
*   Upstream server is **never contacted**.

#### 5. Northbound Response (Gateway to Client)
*   **Status**: `403 Forbidden`
*   **Body**:
    ```json
    {
      "error": "FORBIDDEN",
      "message": "Missing required scope: orders:write",
      "code": 403
    }
    ```
<!-- slide -->
## Test 08: SOAP to REST Transformation (Req 10)
### Scenario: XML SOAP to REST JSON conversion
Client sends an XML SOAP request. The gateway must extract the order ID from the XML, make a REST GET call to the backend, parse the JSON response, and convert it back to a SOAP XML response envelope.

```mermaid
sequenceDiagram
    autonumber
    Client->>Gateway: POST /external/v1/soap/orders (SOAP XML Envelope)
    Note over Gateway: SOAP to REST:<br/>1. Parse SOAP XML and extract orderId<br/>2. Make REST call to backend
    Gateway->>Backend: GET /sb/orders/ORD-001 (REST JSON)
    Backend-->>Gateway: HTTP 200 OK (JSON Order)
    Note over Gateway: REST to SOAP:<br/>Map JSON fields into SOAP XML response Envelope
    Gateway-->>Client: HTTP 200 OK (SOAP XML Envelope)
```

#### 1. Northbound Request (Client to Gateway)
*   **Method & URL**: `POST http://localhost:8280/external/v1/soap/orders`
*   **Headers**:
    ```http
    Content-Type: text/xml
    SOAPAction: "GetOrder"
    Authorization: Bearer <EXTERNAL_TOKEN>
    ```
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

#### 2. Kong Gateway Processing (Lua Plugin)
*   **Phase**: `access` $\to$ `body_filter`
*   **Actions**:
    1.  `access` phase: Extracts `<ord:orderId>` text from XML request using regex/XML parsing (`ORD-001`).
    2.  Rewrites path to `/sb/orders/ORD-001` and method to `GET`. Sets `Content-Type: application/json`.
    3.  `body_filter` phase: Captures REST JSON response from backend.
    4.  Decodes JSON body and maps fields into a SOAP response envelope template.
    5.  Replaces response body with the SOAP XML and updates `Content-Type: text/xml`.

#### 3. WSO2 Gateway Processing (Java Mediators)
*   **Phase**: `ExternalSoapToRestController` & `SoapRestTransformService`
*   **Actions**:
    1.  `ExternalSoapToRestController` forwards payload to `SoapRestTransformService.handleSoapToRest()`.
    2.  XML parser builds DOM Document, evaluates XPath `//*[local-name()='orderId']` to extract `ORD-001`.
    3.  Executes REST request to mock backend `/sb/orders/ORD-001` with `Accept: application/json` header.
    4.  Parses JSON response into Map, feeds values into SOAP response template string (`buildSoapResponse()`).
    5.  Returns a `ResponseEntity` with SOAP XML body and `Content-Type: text/xml`.

#### 4. Southbound Request (Gateway to Backend)
*   **Method & URL**: `GET http://localhost:8080/sb/orders/ORD-001`
*   **Headers**: `Accept: application/json`

#### 5. Southbound Response (Backend to Gateway)
*   **Status**: `200 OK`
*   **Body**: JSON representing order `ORD-001`.

#### 6. Northbound Response (Gateway to Client)
*   **Status**: `200 OK`
*   **Body**:
    ```xml
    <soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ord="http://mife.com/orders">
      <soapenv:Header/>
      <soapenv:Body>
        <ord:GetOrderResponse>
          <ord:orderId>ORD-001</ord:orderId>
          <ord:customerName>Alice Johnson</ord:customerName>
          <ord:product>Enterprise License - Gold</ord:product>
          <ord:amount>2500.0</ord:amount>
          <ord:status>ACTIVE</ord:status>
          <ord:createdAt>2025-01-15T10:30:00Z</ord:createdAt>
        </ord:GetOrderResponse>
      </soapenv:Body>
    </soapenv:Envelope>
    ```
<!-- slide -->
## Test 09: REST to SOAP Transformation (Req 11)
### Scenario: JSON to XML SOAP conversion
Client sends a JSON request. The gateway must map the JSON fields into a SOAP envelope, call the SOAP backend service, parse the XML SOAP response, and return it to the client as JSON.

```mermaid
sequenceDiagram
    autonumber
    Client->>Gateway: POST /external/v1/payments (JSON Body)
    Note over Gateway: REST to SOAP:<br/>Convert JSON properties into SOAP request Envelope
    Gateway->>Backend: POST /sb/soap/payments (SOAP XML)
    Backend-->>Gateway: HTTP 200 OK (SOAP XML Response)
    Note over Gateway: SOAP to REST:<br/>Extract values from XML, convert to JSON
    Gateway-->>Client: HTTP 200 OK (JSON Body)
```

#### 1. Northbound Request (Client to Gateway)
*   **Method & URL**: `POST http://localhost:8280/external/v1/payments`
*   **Headers**:
    ```http
    Content-Type: application/json
    Authorization: Bearer <EXTERNAL_TOKEN>
    ```
*   **Body**: `{"orderId":"ORD-001","amount":"99.99","currency":"usd","description":"Payment"}`

#### 2. Kong Gateway Processing (Lua Plugin)
*   **Phase**: `access` $\to$ `body_filter`
*   **Actions**:
    1.  `access` phase: Decodes request JSON using `cjson`.
    2.  Formats values into a SOAP request body (`ProcessPayment` XML).
    3.  Sets method to `POST`, sets header `SOAPAction: "ProcessPayment"` and path to `/sb/soap/payments`.
    4.  `body_filter` phase: Captures XML response from backend.
    5.  Uses regex/XML helper to extract `transactionId`, `status`, and `message` from SOAP response.
    6.  Encodes values into a JSON string and updates `Content-Type: application/json`.

#### 3. WSO2 Gateway Processing (Java Mediators)
*   **Phase**: `ExternalRestToSoapController` & `SoapRestTransformService`
*   **Actions**:
    1.  `ExternalRestToSoapController` forwards payload to `SoapRestTransformService.handleRestToSoap()`.
    2.  `handleRestToSoap` parses JSON string into map using `ObjectMapper`.
    3.  Formats values into a SOAP request body string (`buildSoapRequestEnvelope()`).
    4.  Calls backend SOAP endpoint `/sb/soap/payments` with `Content-Type: text/xml` and `SOAPAction` headers.
    5.  XML parser parses the returned SOAP XML response, extracts values via XPath.
    6.  Builds JSON output string and returns `ResponseEntity` with `Content-Type: application/json`.

#### 4. Southbound Request (Gateway to Backend)
*   **Method & URL**: `POST http://localhost:8080/sb/soap/payments`
*   **Headers**: `Content-Type: text/xml`, `SOAPAction: "ProcessPayment"`
*   **Body**: XML SOAP Envelope wrapping `<pay:ProcessPayment>`.

#### 5. Southbound Response (Backend to Gateway)
*   **Status**: `200 OK`
*   **Body**: SOAP Envelope XML containing transaction details.

#### 6. Northbound Response (Gateway to Client)
*   **Status**: `200 OK`
*   **Body**:
    ```json
    {
      "transactionId": "TXN-8a08ea2d-959a-4a33-a591-09a41f4d253a",
      "status": "SUCCESS",
      "message": "Payment processed for order ORD-001, amount 99.99 USD"
    }
    ```
<!-- slide -->
## Test 10: Internal & External Separation (Req 12)
### Scenario: Filter Sensitive Fields
Client calls the external API. Gateway must strip sensitive fields (`internalNotes`, `costPrice`, `supplierCode`, etc.) before returning the response. When calling the internal API, the fields must pass through untouched.

```mermaid
sequenceDiagram
    autonumber
    Client->>Gateway: GET /external/v1/orders (External Scope)
    Gateway->>Backend: GET /sb/orders
    Backend-->>Gateway: HTTP 200 (JSON with internalNotes, costPrice)
    Note over Gateway: Filter Phase:<br/>Strips internal fields from JSON body
    Gateway-->>Client: HTTP 200 (JSON Cleaned)
    
    Client->>Gateway: GET /internal/v1/orders (Internal Scope)
    Gateway->>Backend: GET /sb/orders
    Backend-->>Gateway: HTTP 200 (JSON with internalNotes, costPrice)
    Note over Gateway: Filter Phase (Internal Route):<br/>Passes all fields unchanged
    Gateway-->>Client: HTTP 200 (JSON Complete)
```

#### 1. Northbound Requests (Client to Gateway)
*   **External Call**: `GET http://localhost:8280/external/v1/orders` (Auth: `Bearer <EXTERNAL_TOKEN>`)
*   **Internal Call**: `GET http://localhost:8280/internal/v1/orders` (Auth: `Bearer <INTERNAL_TOKEN>`)

#### 2. Kong Gateway Processing (Lua Plugin)
*   **Phase**: `body_filter`
*   **Actions**:
    1.  Decodes response body JSON.
    2.  For **External API**: Recursively parses the table and removes keys matching the blacklist: `costPrice`, `internalNotes`, `supplierCode`, `internalId`, `debugInfo`, `auditTrail`. Re-serializes to JSON.
    3.  For **Internal API**: Detects `is_internal = true` config flag, bypasses blacklist filter and returns backend body.

#### 3. WSO2 Gateway Processing (Java Mediators)
*   **Phase**: `GatewayService` (simulating `ResponseFilterMediator`)
*   **Actions**:
    1.  Executes the HTTP call to the mock backend.
    2.  For **External API** (where `isInternal` parameter is false):
        *   `filterSensitiveFields()` decodes response body JSON using `ObjectMapper`.
        *   Traverses the JSON map/list and removes blacklisted keys.
        *   Re-serializes map to JSON string.
    3.  For **Internal API** (where `isInternal` is true):
        *   Bypasses the filtering step, forwarding the response body exactly as received.

#### 4. Southbound Request (Gateway to Backend)
*   **Method & URL**: `GET http://localhost:8080/sb/orders?pageStart=0&pageSize=20`

#### 5. Southbound Response (Backend to Gateway)
*   **Status**: `200 OK`
*   **Body**: JSON list of orders containing all properties (including internal fields).

#### 6. Northbound Response (Gateway to Client)
*   **External Call**:
    ```json
    {"orders":[{"id":"1","orderId":"ORD-001","customerName":"Alice Johnson","product":"Enterprise License - Gold","amount":2500.0,"status":"ACTIVE","createdAt":"2025-01-15T10:30:00Z"}]}
    ```
*   **Internal Call**:
    ```json
    {"orders":[{"id":"1","orderId":"ORD-001","customerName":"Alice Johnson","product":"Enterprise License - Gold","amount":2500.0,"status":"ACTIVE","createdAt":"2025-01-15T10:30:00Z","internalNotes":"Priority customer - expedited processing","costPrice":1800.0,"supplierCode":"SUP-ACME-001","internalId":"INT-ORD-0001","debugInfo":"debug:order_pipeline=v2"}]}
    ```
```
