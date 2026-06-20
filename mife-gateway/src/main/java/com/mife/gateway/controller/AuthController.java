package com.mife.gateway.controller;

import com.mife.gateway.security.JwtHelper;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;
import java.util.Map;

@RestController
public class AuthController {

    @PostMapping("/auth/token")
    public ResponseEntity<?> generateToken(@RequestBody Map<String, String> request) {
        String clientName = request.getOrDefault("clientName", "test-client");
        String scope = request.getOrDefault("scope", "");
        
        // Expiration defaults to 1 hour
        String token = JwtHelper.generateToken(clientName, scope, 3600);
        
        return ResponseEntity.ok(Map.of(
            "access_token", token,
            "token_type", "Bearer",
            "expires_in", 3600,
            "scope", scope
        ));
    }
}
