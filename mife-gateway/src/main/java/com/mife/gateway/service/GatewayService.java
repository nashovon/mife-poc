package com.mife.gateway.service;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.http.*;
import org.springframework.stereotype.Service;
import org.springframework.web.client.RestTemplate;
import org.springframework.web.util.UriComponentsBuilder;

import java.net.URI;
import java.time.Instant;
import java.time.format.DateTimeFormatter;
import java.util.*;

@Service
public class GatewayService {

    private final RestTemplate restTemplate = new RestTemplate();
    private final ObjectMapper mapper = new ObjectMapper();
    private static final String SB_SECRET_KEY = "mife-sb-secret-key";
    private static final String MOCK_BACKEND_URL = "http://localhost:8080";

    public ResponseEntity<?> forward(
            String targetPath,
            HttpMethod method,
            Map<String, String> nbHeaders,
            Map<String, String> queryParams,
            Object body,
            boolean isInternal) {

        try {
            // 1. Header Alignment & Request/Correlation Tracking
            Map<String, String> sbHeaders = new HashMap<>();
            
            // Correlation ID tracking
            String correlationId = nbHeaders.get("x-correlation-id");
            if (correlationId == null || correlationId.isBlank()) {
                correlationId = UUID.randomUUID().toString();
            }
            sbHeaders.put("X-Correlation-ID", correlationId);

            // Request ID mapping
            String requestId = nbHeaders.get("x-request-id");
            if (requestId != null && !requestId.isBlank()) {
                sbHeaders.put("X-SB-Request-Id", requestId);
            } else {
                sbHeaders.put("X-SB-Request-Id", correlationId);
            }

            // Client Name mapping
            String clientName = nbHeaders.get("x-client-name");
            if (clientName != null && !clientName.isBlank()) {
                sbHeaders.put("X-SB-Source-System", clientName);
            } else {
                sbHeaders.put("X-SB-Source-System", "MIFE-GATEWAY");
            }

            // Add standard gateway headers
            sbHeaders.put("X-SB-Timestamp", DateTimeFormatter.ISO_INSTANT.format(Instant.now()));
            sbHeaders.put("X-SB-Gateway", "MIFE-Spring-Gateway");
            sbHeaders.put("X-SB-Internal", String.valueOf(isInternal));

            // 2. Token Alignment
            // Extract NB Token (either Authorization or X-JWT-Assertion)
            String nbToken = nbHeaders.get("authorization");
            String clientIdentity = "anonymous";
            if (nbToken != null && nbToken.startsWith("Bearer ")) {
                nbToken = nbToken.substring(7);
            } else {
                nbToken = nbHeaders.get("x-jwt-assertion");
            }

            if (nbToken != null && !nbToken.isBlank()) {
                try {
                    // Extract subject
                    String[] parts = nbToken.split("\\.");
                    if (parts.length >= 2) {
                        String payloadJson = new String(Base64.getUrlDecoder().decode(parts[1]));
                        Map<?, ?> payloadMap = mapper.readValue(payloadJson, Map.class);
                        clientIdentity = (String) payloadMap.get("sub");
                    }
                } catch (Exception e) {
                    // Log and ignore
                }
            }

            // NB token must not be blindly forwarded. Set SB-side token.
            String sbToken = generateSbToken(clientIdentity);
            sbHeaders.put("X-SB-Auth-Token", sbToken);
            sbHeaders.put("X-SB-Client-Id", clientIdentity);

            // Remove headers that should not reach SB (e.g. cookie, host, authorization, etc.)
            // Already handled by only forwarding explicit aligned headers.

            // 3. Build target URI with query params
            UriComponentsBuilder uriBuilder = UriComponentsBuilder.fromHttpUrl(MOCK_BACKEND_URL + targetPath);
            queryParams.forEach(uriBuilder::queryParam);
            URI uri = uriBuilder.build(true).toUri();

            // 4. Construct RequestEntity
            HttpHeaders httpHeaders = new HttpHeaders();
            sbHeaders.forEach(httpHeaders::add);
            if (nbHeaders.containsKey("content-type")) {
                httpHeaders.add("Content-Type", nbHeaders.get("content-type"));
            } else {
                httpHeaders.setContentType(MediaType.APPLICATION_JSON);
            }
            httpHeaders.setAccept(Collections.singletonList(MediaType.APPLICATION_JSON));

            HttpEntity<Object> requestEntity = new HttpEntity<>(body, httpHeaders);

            // 5. Call Southbound
            ResponseEntity<String> response = restTemplate.exchange(uri, method, requestEntity, String.class);

            // 6. Handle response filtering (Requirement 12: External/Internal APIs separation)
            String responseBody = response.getBody();
            if (!isInternal && responseBody != null && response.getHeaders().getContentType() != null 
                    && response.getHeaders().getContentType().includes(MediaType.APPLICATION_JSON)) {
                responseBody = filterSensitiveFields(responseBody);
            }

            // Return response
            return ResponseEntity.status(response.getStatusCode())
                    .headers(filterResponseHeaders(response.getHeaders(), isInternal))
                    .body(responseBody);

        } catch (org.springframework.web.client.HttpStatusCodeException e) {
            return ResponseEntity.status(e.getStatusCode())
                    .headers(e.getResponseHeaders())
                    .body(e.getResponseBodyAsString());
        } catch (Exception e) {
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .body(Map.of("error", "GATEWAY_ERROR", "message", e.getMessage()));
        }
    }

    private String generateSbToken(String clientIdentity) {
        String data = clientIdentity + ":" + SB_SECRET_KEY;
        return "SB-TOKEN-" + Base64.getEncoder().encodeToString(data.getBytes());
    }

    @SuppressWarnings("unchecked")
    private String filterSensitiveFields(String json) {
        try {
            Object parsed = mapper.readValue(json, Object.class);
            if (parsed instanceof Map) {
                Map<String, Object> map = (Map<String, Object>) parsed;
                stripFields(map);
                // Also handle nested order objects if they are wrapped in response
                if (map.containsKey("order") && map.get("order") instanceof Map) {
                    stripFields((Map<String, Object>) map.get("order"));
                }
            } else if (parsed instanceof List) {
                List<Map<String, Object>> list = (List<Map<String, Object>>) parsed;
                for (Map<String, Object> map : list) {
                    stripFields(map);
                }
            }
            return mapper.writeValueAsString(parsed);
        } catch (Exception e) {
            return json;
        }
    }

    private void stripFields(Map<String, Object> map) {
        map.remove("internalNotes");
        map.remove("costPrice");
        map.remove("supplierCode");
        map.remove("internalId");
        map.remove("debugInfo");
        map.remove("auditTrail");
        map.remove("creditLimit");
        // Recursively look for orders lists
        if (map.containsKey("orders") && map.get("orders") instanceof List) {
            List<?> ordersList = (List<?>) map.get("orders");
            for (Object item : ordersList) {
                if (item instanceof Map) {
                    stripFields((Map<String, Object>) item);
                }
            }
        }
    }

    private HttpHeaders filterResponseHeaders(HttpHeaders headers, boolean isInternal) {
        HttpHeaders filtered = new HttpHeaders();
        headers.forEach((k, v) -> {
            if (!k.equalsIgnoreCase("Transfer-Encoding") && !k.equalsIgnoreCase("Content-Length") && !k.equalsIgnoreCase("Connection")) {
                if (isInternal || (!k.equalsIgnoreCase("X-SB-Internal-Trace") && !k.equalsIgnoreCase("X-SB-Debug"))) {
                    filtered.put(k, v);
                }
            }
        });
        return filtered;
    }
}
