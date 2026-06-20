package com.mife.mediator;

import org.apache.synapse.MessageContext;
import org.apache.synapse.mediators.AbstractMediator;
import org.apache.synapse.commons.json.JsonUtil;
import org.apache.synapse.core.axis2.Axis2MessageContext;
import org.apache.axis2.Constants;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.Map;

/**
 * TokenAlignmentMediator transforms NB (northbound) JWT tokens into
 * SB (southbound) authentication headers.
 *
 * <p>Reads the NB JWT from the {@code X-JWT-Assertion} header (passed through
 * by APIM), extracts claims, and generates a deterministic SB auth token using
 * HMAC-SHA256. The original NB auth headers are removed so they are never
 * forwarded to backend services.</p>
 *
 * <p>Configurable property: {@code sbSecretKey} (defaults to "mife-sb-secret-key").</p>
 */
public class TokenAlignmentMediator extends AbstractMediator {

    private String sbSecretKey = "mife-sb-secret-key";

    /** No-arg constructor required by Synapse. */
    public TokenAlignmentMediator() {
    }

    public void setSbSecretKey(String sbSecretKey) {
        this.sbSecretKey = sbSecretKey;
    }

    public String getSbSecretKey() {
        return sbSecretKey;
    }

    @Override
    public boolean mediate(MessageContext synCtx) {
        if (log.isDebugEnabled()) {
            log.debug("TokenAlignmentMediator: Starting NB-to-SB token transformation");
        }

        try {
            org.apache.axis2.context.MessageContext axis2Ctx =
                    ((Axis2MessageContext) synCtx).getAxis2MessageContext();

            @SuppressWarnings("unchecked")
            Map<String, Object> transportHeaders =
                    (Map<String, Object>) axis2Ctx.getProperty(
                            org.apache.axis2.context.MessageContext.TRANSPORT_HEADERS);

            if (transportHeaders == null) {
                log.error("TokenAlignmentMediator: No transport headers found");
                return setFaultResponse(synCtx, axis2Ctx, 401,
                        "INVALID_TOKEN", "No transport headers present in request.");
            }

            // Read NB JWT – APIM forwards it as X-JWT-Assertion
            String jwtAssertion = getHeaderValue(transportHeaders, "X-JWT-Assertion");
            if (jwtAssertion == null || jwtAssertion.isEmpty()) {
                // Fallback: try Authorization header directly
                String authHeader = getHeaderValue(transportHeaders, "Authorization");
                if (authHeader != null && authHeader.startsWith("Bearer ")) {
                    jwtAssertion = authHeader.substring(7).trim();
                }
            }

            if (jwtAssertion == null || jwtAssertion.isEmpty()) {
                log.warn("TokenAlignmentMediator: NB JWT token is missing");
                return setFaultResponse(synCtx, axis2Ctx, 401,
                        "INVALID_TOKEN", "NB JWT token is missing. Authorization required.");
            }

            // Decode JWT payload (we trust APIM has already validated the signature)
            String subject;
            try {
                String[] jwtParts = jwtAssertion.split("\\.");
                if (jwtParts.length < 2) {
                    log.warn("TokenAlignmentMediator: Malformed JWT – expected 3 parts, got " + jwtParts.length);
                    return setFaultResponse(synCtx, axis2Ctx, 401,
                            "INVALID_TOKEN", "Malformed JWT token.");
                }

                String payloadJson = new String(
                        Base64.getUrlDecoder().decode(jwtParts[1]), StandardCharsets.UTF_8);

                subject = extractJsonField(payloadJson, "sub");
                // We extract aud and scope for logging / future use
                String audience = extractJsonField(payloadJson, "aud");
                String scope = extractJsonField(payloadJson, "scope");

                if (subject == null || subject.isEmpty()) {
                    log.warn("TokenAlignmentMediator: JWT 'sub' claim is missing");
                    return setFaultResponse(synCtx, axis2Ctx, 401,
                            "INVALID_TOKEN", "JWT 'sub' claim is missing.");
                }

                if (log.isDebugEnabled()) {
                    log.debug("TokenAlignmentMediator: JWT claims – sub=" + subject
                            + ", aud=" + audience + ", scope=" + scope);
                }
            } catch (IllegalArgumentException e) {
                log.error("TokenAlignmentMediator: Failed to decode JWT payload", e);
                return setFaultResponse(synCtx, axis2Ctx, 401,
                        "INVALID_TOKEN", "Failed to decode JWT token.");
            }

            // Generate deterministic SB auth token
            // Key = HMAC-SHA256(sub + ':' + timestamp_minute, sbSecretKey)
            long timestampMinute = System.currentTimeMillis() / 60000;
            String dataToSign = subject + ":" + timestampMinute;
            String sbToken = generateHmacToken(dataToSign, sbSecretKey);

            // Set SB transport headers
            transportHeaders.put("X-SB-Auth-Token", sbToken);
            transportHeaders.put("X-SB-Client-Id", subject);

            // Remove NB auth headers – must NOT be forwarded to SB
            transportHeaders.remove("Authorization");
            transportHeaders.remove("X-JWT-Assertion");

            if (log.isDebugEnabled()) {
                log.debug("TokenAlignmentMediator: SB token generated and headers aligned for client=" + subject);
            }

            return true;

        } catch (Exception e) {
            log.error("TokenAlignmentMediator: Unexpected error during mediation", e);
            try {
                org.apache.axis2.context.MessageContext axis2Ctx =
                        ((Axis2MessageContext) synCtx).getAxis2MessageContext();
                return setFaultResponse(synCtx, axis2Ctx, 401,
                        "INVALID_TOKEN", "An internal error occurred during token processing.");
            } catch (Exception ex) {
                log.error("TokenAlignmentMediator: Failed to set fault response", ex);
                return false;
            }
        }
    }

    /**
     * Generates a Base64-encoded HMAC-SHA256 token.
     */
    private String generateHmacToken(String data, String secret) throws Exception {
        Mac hmac = Mac.getInstance("HmacSHA256");
        SecretKeySpec secretKey = new SecretKeySpec(
                secret.getBytes(StandardCharsets.UTF_8), "HmacSHA256");
        hmac.init(secretKey);
        byte[] hash = hmac.doFinal(data.getBytes(StandardCharsets.UTF_8));
        return Base64.getEncoder().encodeToString(hash);
    }

    /**
     * Extracts a simple string field from a JSON string without requiring a JSON library.
     * Handles both quoted string values and unquoted values (arrays, numbers).
     */
    private String extractJsonField(String json, String field) {
        String searchKey = "\"" + field + "\"";
        int keyIndex = json.indexOf(searchKey);
        if (keyIndex < 0) {
            return null;
        }
        int colonIndex = json.indexOf(':', keyIndex + searchKey.length());
        if (colonIndex < 0) {
            return null;
        }
        int valueStart = colonIndex + 1;
        // Skip whitespace
        while (valueStart < json.length() && Character.isWhitespace(json.charAt(valueStart))) {
            valueStart++;
        }
        if (valueStart >= json.length()) {
            return null;
        }

        if (json.charAt(valueStart) == '"') {
            // Quoted string value
            int valueEnd = json.indexOf('"', valueStart + 1);
            if (valueEnd < 0) {
                return null;
            }
            return json.substring(valueStart + 1, valueEnd);
        } else {
            // Unquoted value (number, boolean, array, object) – read until comma, }, or ]
            int valueEnd = valueStart;
            while (valueEnd < json.length()) {
                char c = json.charAt(valueEnd);
                if (c == ',' || c == '}' || c == ']') {
                    break;
                }
                valueEnd++;
            }
            return json.substring(valueStart, valueEnd).trim();
        }
    }

    /**
     * Gets a header value case-insensitively.
     */
    private String getHeaderValue(Map<String, Object> headers, String headerName) {
        Object value = headers.get(headerName);
        if (value != null) {
            return value.toString();
        }
        // Case-insensitive fallback
        for (Map.Entry<String, Object> entry : headers.entrySet()) {
            if (entry.getKey().equalsIgnoreCase(headerName) && entry.getValue() != null) {
                return entry.getValue().toString();
            }
        }
        return null;
    }

    /**
     * Sets an HTTP fault response with JSON error body and stops mediation.
     */
    private boolean setFaultResponse(MessageContext synCtx,
                                     org.apache.axis2.context.MessageContext axis2Ctx,
                                     int httpStatus, String errorCode, String message) {
        try {
            axis2Ctx.setProperty(Constants.Configuration.MESSAGE_TYPE, "application/json");
            axis2Ctx.setProperty(Constants.Configuration.CONTENT_TYPE, "application/json");
            axis2Ctx.setProperty("HTTP_SC", httpStatus);

            String jsonPayload = "{\"error\":\"" + errorCode + "\",\"message\":\"" + message + "\"}";
            JsonUtil.newJsonPayload(axis2Ctx,
                    jsonPayload, true, true);

            synCtx.setProperty("RESPONSE", "true");
            synCtx.setProperty("NO_ENTITY_BODY", "false");
            synCtx.setTo(null);
        } catch (Exception e) {
            log.error("TokenAlignmentMediator: Error setting fault response", e);
        }
        return false;
    }
}
