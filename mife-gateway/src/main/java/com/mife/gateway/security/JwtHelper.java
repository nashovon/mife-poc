package com.mife.gateway.security;

import com.fasterxml.jackson.databind.ObjectMapper;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.HashMap;
import java.util.Map;

public class JwtHelper {

    private static final String SECRET = "mife-apim-gateway-secret-key-32bytes-long";
    private static final ObjectMapper MAPPER = new ObjectMapper();

    public static String generateToken(String sub, String scope, long expirySeconds) {
        try {
            Map<String, Object> header = new HashMap<>();
            header.put("alg", "HS256");
            header.put("typ", "JWT");

            Map<String, Object> payload = new HashMap<>();
            payload.put("sub", sub);
            payload.put("scope", scope);
            payload.put("exp", (System.currentTimeMillis() / 1000) + expirySeconds);

            String headerJson = MAPPER.writeValueAsString(header);
            String payloadJson = MAPPER.writeValueAsString(payload);

            String headerBase64 = base64UrlEncode(headerJson.getBytes(StandardCharsets.UTF_8));
            String payloadBase64 = base64UrlEncode(payloadJson.getBytes(StandardCharsets.UTF_8));

            String content = headerBase64 + "." + payloadBase64;
            String signature = sign(content, SECRET);

            return content + "." + signature;
        } catch (Exception e) {
            throw new RuntimeException("Error generating JWT", e);
        }
    }

    @SuppressWarnings("unchecked")
    public static Map<String, Object> validateAndParse(String token) {
        try {
            String[] parts = token.split("\\.");
            if (parts.length != 3) {
                throw new IllegalArgumentException("Invalid token format");
            }

            String content = parts[0] + "." + parts[1];
            String expectedSig = sign(content, SECRET);

            if (!expectedSig.equals(parts[2])) {
                throw new SecurityException("Signature verification failed");
            }

            byte[] payloadBytes = Base64.getUrlDecoder().decode(parts[1]);
            Map<String, Object> payload = MAPPER.readValue(payloadBytes, Map.class);

            // Check expiration
            Number exp = (Number) payload.get("exp");
            if (exp != null && exp.longValue() * 1000 < System.currentTimeMillis()) {
                throw new SecurityException("Token expired");
            }

            return payload;
        } catch (Exception e) {
            throw new RuntimeException("JWT validation failed: " + e.getMessage(), e);
        }
    }

    private static String sign(String data, String secret) throws Exception {
        Mac sha256HMAC = Mac.getInstance("HmacSHA256");
        SecretKeySpec secretKey = new SecretKeySpec(secret.getBytes(StandardCharsets.UTF_8), "HmacSHA256");
        sha256HMAC.init(secretKey);
        byte[] hash = sha256HMAC.doFinal(data.getBytes(StandardCharsets.UTF_8));
        return base64UrlEncode(hash);
    }

    private static String base64UrlEncode(byte[] bytes) {
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }
}
