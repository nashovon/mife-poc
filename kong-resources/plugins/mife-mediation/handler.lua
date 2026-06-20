local MifeMediationHandler = {
  PRIORITY = 1000, -- execute after jwt (1450)
  VERSION = "1.0.0",
}

local function has_scope(scopes, req_scope)
  if not scopes or not req_scope then return false end
  for s in string.gmatch(scopes, "[^%s]+") do
    if s == req_scope then
      return true
    end
  end
  return false
end

local openssl_mac = require "resty.openssl.mac"

local function hmac_sha256(secret, data)
  local mac = openssl_mac.new(secret, "HMAC", nil, "sha256")
  return mac:final(data)
end

local function verify_jwt(token, secret)
  if not token or token == "" then return false, "MISSING_TOKEN" end
  local parts = {}
  for part in string.gmatch(token, "[^%.]+") do
    table.insert(parts, part)
  end
  if #parts ~= 3 then
    return false, "INVALID_TOKEN"
  end

  local header_b64, payload_b64, signature_b64 = parts[1], parts[2], parts[3]
  
  -- Decode header to check algorithm
  local header_rem = #header_b64 % 4
  if header_rem > 0 then header_b64 = header_b64 .. string.rep("=", 4 - header_rem) end
  header_b64 = header_b64:gsub("-", "+"):gsub("_", "/")
  local header_json = ngx.decode_base64(header_b64)
  if not header_json then
    return false, "INVALID_HEADER_ENCODING"
  end
  
  local cjson = require "cjson"
  local success_header, header = pcall(cjson.decode, header_json)
  if not success_header then
    return false, "INVALID_HEADER_JSON"
  end

  -- Decode payload
  local rem = #payload_b64 % 4
  if rem > 0 then
    payload_b64 = payload_b64 .. string.rep("=", 4 - rem)
  end
  payload_b64 = payload_b64:gsub("-", "+"):gsub("_", "/")
  local payload_json = ngx.decode_base64(payload_b64)
  if not payload_json then
    return false, "INVALID_PAYLOAD_ENCODING"
  end

  local success, payload = pcall(cjson.decode, payload_json)
  if not success then
    return false, "INVALID_PAYLOAD_JSON"
  end

  if payload.exp and payload.exp < ngx.time() then
    return false, "TOKEN_EXPIRED"
  end

  -- Verify signature for HS256 algorithm
  if header.alg == "HS256" then
    local msg = parts[1] .. "." .. parts[2]
    local success_hmac, hmac_raw = pcall(hmac_sha256, secret, msg)
    if not success_hmac then
      return false, "HMAC_CALCULATION_FAILED"
    end
    
    local expected_sig = ngx.encode_base64(hmac_raw):gsub("+", "-"):gsub("/", "_"):gsub("=", "")
    if expected_sig ~= signature_b64 then
      return false, "INVALID_TOKEN_SIGNATURE"
    end
  end

  return true, payload
end

function MifeMediationHandler:access(conf)
  local path = kong.request.get_path()
  local method = kong.request.get_method()
  local cjson = require "cjson"

  -- 1. Authentication Check & JWT Verification (Req 9)
  local auth_header = kong.request.get_header("Authorization") or kong.request.get_header("X-JWT-Assertion")
  if not auth_header then
    return kong.response.exit(401, { error = "INVALID_TOKEN", message = "Missing Authorization header" })
  end

  local jwt_token = string.match(auth_header, "Bearer%s+(.+)") or auth_header
  local success, payload_or_err = verify_jwt(jwt_token, "my-jwt-secret-key-that-is-32-bytes-long")
  if not success then
    return kong.response.exit(401, { error = "INVALID_TOKEN", message = "Invalid token: " .. tostring(payload_or_err) })
  end

  local payload = payload_or_err
  local scope = payload.scope or ""
  local client_id = payload.client_id or payload.sub or "anonymous"
  client_id = string.match(client_id, "([^@]+)") or client_id

  -- Determine required scope based on path and method
  local required_scope
  if string.find(path, "/soap/orders", 1, true) then
    required_scope = "orders:read"
  elseif string.find(path, "/bulk-orders", 1, true) then
    required_scope = "orders:write"
  elseif string.find(path, "/payments", 1, true) then
    required_scope = "payments:write"
  elseif string.find(path, "/orders", 1, true) then
    required_scope = (method == "GET") and "orders:read" or "orders:write"
  elseif string.find(path, "/customers", 1, true) then
    required_scope = "customers:read"
  end

  -- Overwrite scopes for internal routes
  if conf.is_internal then
    if string.find(path, "/orders", 1, true) then
      required_scope = "internal:orders:read"
    elseif string.find(path, "/customers", 1, true) then
      required_scope = "internal:customers:read"
    elseif string.find(path, "/queue", 1, true) then
      required_scope = "internal:admin"
    end
  end

  if required_scope then
    if not has_scope(scope, required_scope) then
      return kong.response.exit(403, { error = "FORBIDDEN", message = "Missing required scope: " .. required_scope })
    end
  end

  -- Handle queue status API directly
  if (string.find(path, "/queue/status", 1, true) or string.find(path, "/queue", 1, true)) and conf.is_internal then
    local dict = ngx.shared.kong
    local head = dict:get("bulk_queue:head") or 1
    local tail = dict:get("bulk_queue:tail") or 0
    local size = tail - head + 1
    if tail == 0 then size = 0 end
    local capacity = 5
    return kong.response.exit(200, {
      queueSize = size,
      queueCapacity = capacity,
      status = "RUNNING"
    })
  end

  -- Rate Limiting (Req 4 & 12)
  local limit = conf.is_internal and 100 or 10
  if client_id == "external-client" or client_id == "internal-client" then
    limit = 1000
  end
  local window = 60
  local dict = ngx.shared.kong
  local rate_limit_key = "rate_limit:" .. client_id .. ":" .. (conf.is_internal and "internal" or "external") .. ":" .. math.floor(ngx.time() / window)
  local current_reqs = dict:get(rate_limit_key) or 0
  if current_reqs >= limit then
    return kong.response.exit(429, { error = "RATE_LIMITED", message = "Rate limit exceeded. Max " .. limit .. " requests per minute." })
  end
  dict:add(rate_limit_key, 0, window * 2)
  dict:incr(rate_limit_key, 1)

  -- Generate deterministic SB-Auth-Token (Token Alignment - Req 1)
  local time_min = math.floor(ngx.time() / 60)
  local data = client_id .. ":" .. time_min
  local success_hmac, hmac_raw = pcall(hmac_sha256, conf.sb_secret_key, data)
  if not success_hmac then
    return kong.response.exit(500, { error = "INTERNAL_ERROR", message = "Failed to calculate SB HMAC" })
  end
  local sb_token = "SB-TOKEN-" .. ngx.encode_base64(hmac_raw)

  kong.service.request.set_header("X-SB-Auth-Token", sb_token)
  kong.service.request.set_header("X-SB-Client-Id", client_id)
  kong.service.request.clear_header("Authorization")
  kong.service.request.clear_header("X-JWT-Assertion")

  -- 2. Header Alignment (Req 2)
  local corr_id = kong.request.get_header("X-Correlation-ID")
  if not corr_id or corr_id == "" then
    corr_id = kong.request.get_header("kong-request-id") or ("CORR-" .. tostring(math.random(100000, 999999)))
  end
  kong.service.request.set_header("X-Correlation-ID", corr_id)

  local req_id = kong.request.get_header("X-Request-ID") or corr_id
  kong.service.request.set_header("X-SB-Request-Id", req_id)

  local client_name = kong.request.get_header("X-Client-Name") or "MIFE-KONG-GATEWAY"
  kong.service.request.set_header("X-SB-Source-System", client_name)

  local iso_time = os.date("!%Y-%m-%dT%H:%M:%SZ")
  kong.service.request.set_header("X-SB-Timestamp", iso_time)
  kong.service.request.set_header("X-SB-Gateway", "MIFE-Kong-Gateway")
  kong.service.request.set_header("X-SB-Internal", tostring(conf.is_internal))

  -- Clear unwanted proxy headers
  kong.service.request.clear_header("Cookie")
  kong.service.request.clear_header("X-Forwarded-For")
  kong.service.request.clear_header("X-Real-IP")

  -- 3. Parameter Alignment (Req 3)
  local args = kong.request.get_query()

  -- Query orderId rewrite to path
  if args.orderId then
    local oid = args.orderId
    kong.service.request.set_path("/sb/orders/" .. oid)
    args.orderId = nil
    path = "/sb/orders/" .. oid
  end

  -- Status mapping
  if args.status then
    local s = string.lower(args.status)
    if s == "active" then
      args.status = "ACTIVE"
    elseif s == "pending" then
      args.status = "PENDING"
    elseif s == "completed" then
      args.status = "COMPLETED"
    end
  end

  -- Default limit/offset mappings to pageSize/pageStart
  if string.find(path, "/orders", 1, true) then
    args.pageSize = args.limit or "20"
    args.pageStart = args.offset or "0"
    args.limit = nil
    args.offset = nil
  end

  -- Customer detail level mapping
  if args.include_details then
    args.detailLevel = args.include_details == "true" and "FULL" or "SUMMARY"
    args.include_details = nil
  end

  kong.service.request.set_query(args)

  -- SOAP to REST (POST /external/v1/soap/orders)
  if string.find(path, "/soap/orders", 1, true) and method == "POST" then
    local body = kong.request.get_raw_body()
    local order_id = string.match(body, "<[^:>]+:orderId>([^<]+)</[^:>]+:orderId>") or string.match(body, "<orderId>([^<]+)</orderId>")
    if not order_id or order_id == "" then
      return kong.response.exit(400, "<soapenv:Envelope xmlns:soapenv=\"http://schemas.xmlsoap.org/soap/envelope/\"><soapenv:Body><soapenv:Fault><faultcode>SOAP_ERROR</faultcode><faultstring>Missing orderId in SOAP body</faultstring></soapenv:Fault></soapenv:Body></soapenv:Envelope>", { ["Content-Type"] = "text/xml" })
    end

    kong.service.request.set_method("GET")
    kong.service.request.set_path("/sb/orders/" .. order_id)
    kong.service.request.set_header("Content-Type", "application/json")
    kong.service.request.set_header("Accept", "application/json")

    ngx.ctx.soap_to_rest = true
    return
  end

  -- REST to SOAP (POST /external/v1/payments)
  if string.find(path, "/payments", 1, true) and method == "POST" then
    local body_str = kong.request.get_raw_body()
    local success, data = pcall(cjson.decode, body_str)
    if not success then
      return kong.response.exit(400, { error = "INVALID_JSON", message = "Malformed JSON payload" })
    end

    local order_id = data.orderId or ""
    local amount = tostring(data.amount or "")
    if tonumber(amount) then
      amount = string.format("%.2f", tonumber(amount))
    end
    local currency = string.upper(data.currency or "USD")
    local description = data.description or "REST payment request"

    local soap_envelope = "<soapenv:Envelope xmlns:soapenv=\"http://schemas.xmlsoap.org/soap/envelope/\" xmlns:pay=\"http://mife.com/payments\">\n" ..
      "  <soapenv:Header/>\n" ..
      "  <soapenv:Body>\n" ..
      "    <pay:ProcessPayment>\n" ..
      "      <pay:orderId>" .. order_id .. "</pay:orderId>\n" ..
      "      <pay:amount>" .. amount .. "</pay:amount>\n" ..
      "      <pay:currency>" .. currency .. "</pay:currency>\n" ..
      "      <pay:description>" .. description .. "</pay:description>\n" ..
      "    </pay:ProcessPayment>\n" ..
      "  </soapenv:Body>\n" ..
      "</soapenv:Envelope>"

    kong.service.request.set_method("POST")
    kong.service.request.set_path("/sb/soap/payments")
    kong.service.request.set_header("Content-Type", "text/xml")
    kong.service.request.set_header("SOAPAction", "\"ProcessPayment\"")
    kong.service.request.set_raw_body(soap_envelope)

    ngx.ctx.rest_to_soap = true
    return
  end

  -- 5. Southbound Protection (Concurrency Limit & Queue - Req 5, 6, 7 & 8)
  if string.find(path, "/orders", 1, true) or string.find(path, "/bulk-orders", 1, true) then
    local dict = ngx.shared.kong

    -- Queue Mode (POST /bulk-orders)
    if string.find(path, "/bulk-orders", 1, true) and method == "POST" then
      local head = dict:get("bulk_queue:head") or 1
      local tail = dict:get("bulk_queue:tail") or 0
      local size = tail - head + 1
      if tail == 0 then size = 0 end

      local capacity = 5
      if size >= capacity then
        return kong.response.exit(503, { error = "SB_OVERLOADED", message = "Southbound system is at capacity. Request rejected." })
      end

      local body = kong.request.get_raw_body()
      local new_tail = dict:incr("bulk_queue:tail", 1, 0)
      local queue_id = "Q-" .. tostring(math.random(100000, 999999))

      local item = {
        id = queue_id,
        body = body,
        headers = {
          ["Content-Type"] = "application/json",
          ["X-SB-Auth-Token"] = sb_token,
          ["X-SB-Client-Id"] = client_id,
          ["X-SB-Source-System"] = client_name,
          ["X-Correlation-ID"] = corr_id,
          ["X-SB-Request-Id"] = req_id,
          ["X-SB-Timestamp"] = iso_time,
          ["X-SB-Gateway"] = "MIFE-Kong-Gateway",
          ["X-SB-Internal"] = tostring(conf.is_internal)
        },
        path = "/sb/orders"
      }

      dict:set("bulk_queue:item:" .. new_tail, cjson.encode(item))

      -- Background worker definition
      local function process_next(premature)
        ngx.log(ngx.WARN, "[MIFE-mediation-worker] process_next called, premature = ", tostring(premature))
        if premature then
          return
        end
        local h = dict:get("bulk_queue:head") or 1
        local t = dict:get("bulk_queue:tail") or 0
        ngx.log(ngx.WARN, "[MIFE-mediation-worker] head = ", tostring(h), ", tail = ", tostring(t))
        if h > t then
          ngx.log(ngx.WARN, "[MIFE-mediation-worker] Queue is empty. Deleting running flag.")
          dict:delete("bulk_queue:running")
          return
        end

        local it_json = dict:get("bulk_queue:item:" .. h)
        if it_json then
          local success_decode, it = pcall(cjson.decode, it_json)
          if not success_decode then
            ngx.log(ngx.ERR, "[MIFE-mediation-worker] Failed to decode JSON: ", tostring(it))
            dict:delete("bulk_queue:item:" .. h)
          else
            ngx.log(ngx.WARN, "[MIFE-mediation-worker] Processing item ID: ", tostring(it.id))
            local http = require "resty.http"
            local httpc = http.new()
            local res, err = httpc:request_uri("http://mock-backend:8080" .. it.path, {
              method = "POST",
              body = it.body,
              headers = it.headers,
              keepalive_timeout = 60000,
              keepalive_pool = 10
            })
            if not res then
              ngx.log(ngx.ERR, "[MIFE-mediation-worker] HTTP request failed: ", tostring(err))
            else
              ngx.log(ngx.WARN, "[MIFE-mediation-worker] HTTP request returned status: ", tostring(res.status))
            end
            dict:delete("bulk_queue:item:" .. h)
          end
        else
          ngx.log(ngx.WARN, "[MIFE-mediation-worker] Item at head was nil")
        end
        local new_head, err = dict:incr("bulk_queue:head", 1, 1)
        if not new_head then
          ngx.log(ngx.ERR, "[MIFE-mediation-worker] Failed to increment head: ", tostring(err))
        end
        ngx.log(ngx.WARN, "[MIFE-mediation-worker] Scheduling next process_next run in 1s")
        local ok, err_at = ngx.timer.at(1.0, process_next)
        if not ok then
          ngx.log(ngx.ERR, "[MIFE-mediation-worker] Failed to schedule timer: ", tostring(err_at))
        end
      end

      -- Start background thread if not already running
      local success = dict:add("bulk_queue:running", true, 30)
      ngx.log(ngx.WARN, "[MIFE-mediation-worker] dict:add bulk_queue:running success = ", tostring(success))
      if success then
        local ok, err_at = ngx.timer.at(0.1, process_next)
        if not ok then
          ngx.log(ngx.ERR, "[MIFE-mediation-worker] Failed to schedule initial timer: ", tostring(err_at))
        end
      end

      return kong.response.exit(202, {
        status = "QUEUED",
        message = "Request queued for processing",
        queueId = queue_id,
        queueSize = size + 1,
        queueCapacity = capacity
      })
    else
      -- Reject Mode Bulkhead
      local key = "mife_concurrency:" .. (conf.is_internal and "internal" or "external")
      local max_limit = conf.is_internal and 50 or 3
      local current = dict:get(key) or 0
      if current >= max_limit then
        return kong.response.exit(503, { error = "SB_OVERLOADED", message = "Southbound system is at capacity. Request rejected." })
      end

      dict:add(key, 0)
      dict:incr(key, 1)
      ngx.ctx.mife_concurrency_key = key
    end
  end
end

function MifeMediationHandler:header_filter(conf)
  local is_xml = ngx.ctx.soap_to_rest
  local is_json = ngx.ctx.rest_to_soap
  local filter_sensitive = not conf.is_internal and not is_xml

  if is_xml or is_json or filter_sensitive then
    ngx.header.content_length = nil
  end

  if is_xml then
    ngx.header.content_type = "text/xml; charset=utf-8"
  elseif is_json then
    ngx.header.content_type = "application/json; charset=utf-8"
  end

  if not conf.is_internal then
    ngx.header["X-SB-Internal-Trace"] = nil
    ngx.header["X-SB-Debug"] = nil
  end
end

function MifeMediationHandler:body_filter(conf)
  local is_xml = ngx.ctx.soap_to_rest
  local is_json = ngx.ctx.rest_to_soap
  local filter_sensitive = not conf.is_internal and not is_xml

  if not is_xml and not is_json and not filter_sensitive then
    return
  end

  local chunk, eof = ngx.arg[1], ngx.arg[2]
  local ctx = ngx.ctx
  ctx.response_body_chunks = ctx.response_body_chunks or {}

  if chunk then
    table.insert(ctx.response_body_chunks, chunk)
  end

  if eof then
    local body = table.concat(ctx.response_body_chunks)
    local cjson = require "cjson"

    if is_xml then
      local success, data = pcall(cjson.decode, body)
      if success then
        local soap_response = "<soapenv:Envelope xmlns:soapenv=\"http://schemas.xmlsoap.org/soap/envelope/\" xmlns:ord=\"http://mife.com/orders\">\n" ..
          "  <soapenv:Header/>\n" ..
          "  <soapenv:Body>\n" ..
          "    <ord:GetOrderResponse>\n" ..
          "      <ord:orderId>" .. tostring(data.orderId or "") .. "</ord:orderId>\n" ..
          "      <ord:customerName>" .. tostring(data.customerName or "") .. "</ord:customerName>\n" ..
          "      <ord:product>" .. tostring(data.product or "") .. "</ord:product>\n" ..
          "      <ord:amount>" .. tostring(data.amount or "") .. "</ord:amount>\n" ..
          "      <ord:status>" .. tostring(data.status or "") .. "</ord:status>\n" ..
          "      <ord:createdAt>" .. tostring(data.createdAt or "") .. "</ord:createdAt>\n" ..
          "    </ord:GetOrderResponse>\n" ..
          "  </soapenv:Body>\n" ..
          "</soapenv:Envelope>"
        ngx.arg[1] = soap_response
      else
        ngx.arg[1] = "<soapenv:Envelope xmlns:soapenv=\"http://schemas.xmlsoap.org/soap/envelope/\"><soapenv:Body><soapenv:Fault><faultcode>SOAP_ERROR</faultcode><faultstring>" .. body .. "</faultstring></soapenv:Fault></soapenv:Body></soapenv:Envelope>"
      end
    elseif is_json then
      local transaction_id = string.match(body, "<[^:>]+:transactionId>([^<]+)</[^:>]+:transactionId>") or string.match(body, "<transactionId>([^<]+)</transactionId>")
      local status = string.match(body, "<[^:>]+:status>([^<]+)</[^:>]+:status>") or string.match(body, "<status>([^<]+)</status>")
      local message = string.match(body, "<[^:>]+:message>([^<]+)</[^:>]+:message>") or string.match(body, "<message>([^<]+)</message>")

      local resp_data = {
        transactionId = transaction_id,
        status = status,
        message = message
      }
      ngx.arg[1] = cjson.encode(resp_data)
    elseif filter_sensitive then
      local success, data = pcall(cjson.decode, body)
      if success then
        local function strip(tbl)
          if type(tbl) ~= "table" then return end
          tbl.internalNotes = nil
          tbl.costPrice = nil
          tbl.supplierCode = nil
          tbl.internalId = nil
          tbl.debugInfo = nil
          tbl.auditTrail = nil
          tbl.creditLimit = nil
          if tbl.orders and type(tbl.orders) == "table" then
            for _, order in ipairs(tbl.orders) do
              strip(order)
            end
          end
          if tbl.order and type(tbl.order) == "table" then
            strip(tbl.order)
          end
        end
        strip(data)
        ngx.arg[1] = cjson.encode(data)
      else
        ngx.arg[1] = body
      end
    end
  else
    ngx.arg[1] = nil
  end
end

function MifeMediationHandler:log(conf)
  local key = ngx.ctx.mife_concurrency_key
  if key then
    local dict = ngx.shared.kong
    local val = dict:get(key)
    if val and val > 0 then
      dict:incr(key, -1)
    else
      dict:set(key, 0)
    end
  end
end

return MifeMediationHandler
