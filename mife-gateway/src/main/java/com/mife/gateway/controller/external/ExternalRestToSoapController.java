package com.mife.gateway.controller.external;

import com.mife.gateway.service.SoapRestTransformService;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import jakarta.servlet.http.HttpServletRequest;
import java.util.Base64;
import java.util.Map;

@RestController
@RequestMapping("/external/v1/payments")
public class ExternalRestToSoapController {

    private final SoapRestTransformService transformService;

    public ExternalRestToSoapController(SoapRestTransformService transformService) {
        this.transformService = transformService;
    }

    @PostMapping(consumes = "application/json", produces = "application/json")
    public ResponseEntity<String> restToSoap(
            @RequestBody String jsonBody,
            HttpServletRequest request) {

        // Resolve SB Token for SB systems (Token Alignment)
        String authHeader = request.getHeader("Authorization");
        String jwtToken = null;
        if (authHeader != null && authHeader.startsWith("Bearer ")) {
            jwtToken = authHeader.substring(7);
        } else {
            jwtToken = request.getHeader("X-JWT-Assertion");
        }

        String clientIdentity = "anonymous";
        if (jwtToken != null && !jwtToken.isBlank()) {
            try {
                String[] parts = jwtToken.split("\\.");
                if (parts.length >= 2) {
                    String payloadJson = new String(Base64.getUrlDecoder().decode(parts[1]));
                    com.fasterxml.jackson.databind.ObjectMapper mapper = new com.fasterxml.jackson.databind.ObjectMapper();
                    Map<?, ?> payloadMap = mapper.readValue(payloadJson, Map.class);
                    clientIdentity = (String) payloadMap.get("sub");
                }
            } catch (Exception e) {
                // Ignore
            }
        }

        String sbToken = "SB-TOKEN-" + Base64.getEncoder().encodeToString((clientIdentity + ":mife-sb-secret-key").getBytes());

        return transformService.handleRestToSoap(jsonBody, sbToken);
    }
}
