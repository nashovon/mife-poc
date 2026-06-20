package com.mife.gateway.controller.internal;

import com.mife.gateway.service.GatewayService;
import org.springframework.http.HttpMethod;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import jakarta.servlet.http.HttpServletRequest;
import java.util.HashMap;
import java.util.Map;

@RestController
@RequestMapping("/internal/v1/customers")
public class InternalCustomerController {

    private final GatewayService gatewayService;

    public InternalCustomerController(GatewayService gatewayService) {
        this.gatewayService = gatewayService;
    }

    @GetMapping("/{id}")
    public ResponseEntity<?> getCustomer(
            @PathVariable String id,
            HttpServletRequest request) {

        Map<String, String> headers = getHeadersMap(request);
        Map<String, String> queryParams = new HashMap<>();
        // Internal default detailLevel is FULL
        queryParams.put("detailLevel", "FULL");

        return gatewayService.forward("/sb/customers/" + id, HttpMethod.GET, headers, queryParams, null, true);
    }

    private Map<String, String> getHeadersMap(HttpServletRequest request) {
        Map<String, String> map = new HashMap<>();
        java.util.Enumeration<String> headerNames = request.getHeaderNames();
        while (headerNames.hasMoreElements()) {
            String key = headerNames.nextElement();
            map.put(key.toLowerCase(), request.getHeader(key));
        }
        return map;
    }
}
