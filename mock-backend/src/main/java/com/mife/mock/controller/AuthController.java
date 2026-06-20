package com.mife.mock.controller;

import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.security.Keys;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import javax.crypto.SecretKey;
import java.nio.charset.StandardCharsets;
import java.util.Date;
import java.util.HashMap;
import java.util.Map;

@RestController
@RequestMapping("/auth")
public class AuthController {

    private static final String JWT_SECRET = "my-jwt-secret-key-that-is-32-bytes-long";

    @PostMapping("/token")
    public ResponseEntity<?> generateToken(@RequestBody Map<String, String> request) {
        String clientName = request.get("clientName");
        String scope = request.getOrDefault("scope", "");

        if (clientName == null || clientName.isBlank()) {
            return ResponseEntity.badRequest().body(Map.of("error", "Missing clientName"));
        }

        SecretKey key = Keys.hmacShaKeyFor(JWT_SECRET.getBytes(StandardCharsets.UTF_8));

        Date now = new Date();
        Date expiry = new Date(now.getTime() + 3600000); // 1 hour

        Map<String, Object> claims = new HashMap<>();
        claims.put("sub", clientName);
        claims.put("iss", clientName); // Kong matches consumer key by issuer claim
        claims.put("scope", scope);

        String jwt = Jwts.builder()
                .claims(claims)
                .issuedAt(now)
                .expiration(expiry)
                .signWith(key, Jwts.SIG.HS256)
                .compact();

        Map<String, Object> response = new HashMap<>();
        response.put("access_token", jwt);
        response.put("token_type", "Bearer");
        response.put("expires_in", 3600);

        return ResponseEntity.ok(response);
    }
}
