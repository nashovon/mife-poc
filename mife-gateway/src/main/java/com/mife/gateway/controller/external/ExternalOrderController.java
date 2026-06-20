package com.mife.gateway.controller.external;

import com.mife.gateway.service.GatewayService;
import org.springframework.http.HttpMethod;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import jakarta.servlet.http.HttpServletRequest;
import java.util.HashMap;
import java.util.Map;

@RestController
@RequestMapping("/external/v1/orders")
public class ExternalOrderController {

    private final GatewayService gatewayService;

    public ExternalOrderController(GatewayService gatewayService) {
        this.gatewayService = gatewayService;
    }

    @GetMapping
    public ResponseEntity<?> getOrders(
            @RequestParam(required = false) String orderId,
            @RequestParam(required = false) String status,
            @RequestParam(required = false) String limit,
            @RequestParam(required = false) String offset,
            HttpServletRequest request) {

        // Collect request headers
        Map<String, String> headers = getHeadersMap(request);

        // Parameter Alignment (Requirement 3)
        // 1. Support path parameter rewrite from query orderId
        if (orderId != null && !orderId.isBlank()) {
            Map<String, String> queryParams = new HashMap<>();
            return gatewayService.forward("/sb/orders/" + orderId, HttpMethod.GET, headers, queryParams, null, false);
        }

        // 2. Query parameter mapping and default values
        Map<String, String> mappedParams = new HashMap<>();
        
        // Map status value
        if (status != null) {
            if ("active".equalsIgnoreCase(status)) {
                mappedParams.put("status", "ACTIVE");
            } else if ("pending".equalsIgnoreCase(status)) {
                mappedParams.put("status", "PENDING");
            } else if ("completed".equalsIgnoreCase(status)) {
                mappedParams.put("status", "COMPLETED");
            } else {
                mappedParams.put("status", status);
            }
        }

        // Map limit -> pageSize, offset -> pageStart and apply defaults
        mappedParams.put("pageSize", limit != null ? limit : "20");
        mappedParams.put("pageStart", offset != null ? offset : "0");

        return gatewayService.forward("/sb/orders", HttpMethod.GET, headers, mappedParams, null, false);
    }

    @GetMapping("/{id}")
    public ResponseEntity<?> getOrderById(
            @PathVariable String id,
            HttpServletRequest request) {
        Map<String, String> headers = getHeadersMap(request);
        return gatewayService.forward("/sb/orders/" + id, HttpMethod.GET, headers, new HashMap<>(), null, false);
    }

    @PostMapping
    public ResponseEntity<?> createOrder(
            @RequestBody Object body,
            HttpServletRequest request) {
        Map<String, String> headers = getHeadersMap(request);
        return gatewayService.forward("/sb/orders", HttpMethod.POST, headers, new HashMap<>(), body, false);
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
