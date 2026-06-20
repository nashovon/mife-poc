package com.mife.gateway.controller.internal;

import com.mife.gateway.service.GatewayService;
import org.springframework.http.HttpMethod;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import jakarta.servlet.http.HttpServletRequest;
import java.util.HashMap;
import java.util.Map;

@RestController
@RequestMapping("/internal/v1/orders")
public class InternalOrderController {

    private final GatewayService gatewayService;

    public InternalOrderController(GatewayService gatewayService) {
        this.gatewayService = gatewayService;
    }

    @GetMapping
    public ResponseEntity<?> getOrders(
            @RequestParam(required = false) String status,
            @RequestParam(required = false) String limit,
            @RequestParam(required = false) String offset,
            HttpServletRequest request) {

        Map<String, String> headers = getHeadersMap(request);

        Map<String, String> queryParams = new HashMap<>();
        if (status != null) queryParams.put("status", status);
        queryParams.put("pageSize", limit != null ? limit : "20");
        queryParams.put("pageStart", offset != null ? offset : "0");

        // Forward as internal request (isInternal=true, no sensitive field stripping)
        return gatewayService.forward("/sb/orders", HttpMethod.GET, headers, queryParams, null, true);
    }

    @GetMapping("/{id}")
    public ResponseEntity<?> getOrderById(
            @PathVariable String id,
            HttpServletRequest request) {
        Map<String, String> headers = getHeadersMap(request);
        return gatewayService.forward("/sb/orders/" + id, HttpMethod.GET, headers, new HashMap<>(), null, true);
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
