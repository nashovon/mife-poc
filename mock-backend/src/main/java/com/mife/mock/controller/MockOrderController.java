package com.mife.mock.controller;

import com.mife.mock.model.Order;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.time.Instant;
import java.util.*;
import java.util.stream.Collectors;

@RestController
@RequestMapping("/sb/orders")
public class MockOrderController {

    private static final List<Order> MOCK_ORDERS = List.of(
            new Order("1", "ORD-001", "Alice Johnson", "Enterprise License - Gold",
                    2500.00, "ACTIVE", "2025-01-15T10:30:00Z",
                    "Priority customer - expedited processing", 1800.00, "SUP-ACME-001",
                    "INT-ORD-0001", "debug:order_pipeline=v2,routing=direct", "Created by system|2025-01-15T10:30:00Z|Modified by admin|2025-01-15T11:00:00Z"),
            new Order("2", "ORD-002", "Bob Smith", "API Gateway Subscription",
                    1200.00, "PENDING", "2025-02-20T14:15:00Z",
                    "Awaiting manager approval - budget review Q2", 850.00, "SUP-TECH-042",
                    "INT-ORD-0002", "debug:order_pipeline=v2,routing=queued", "Created by api|2025-02-20T14:15:00Z"),
            new Order("3", "ORD-003", "Carol Davis", "Data Analytics Platform",
                    4800.00, "COMPLETED", "2025-03-10T09:00:00Z",
                    "Bulk discount applied - 15% off list price", 3200.00, "SUP-DATA-007",
                    "INT-ORD-0003", "debug:order_pipeline=v1,routing=legacy", "Created by sales|2025-03-10T09:00:00Z|Completed|2025-03-25T16:00:00Z"),
            new Order("4", "ORD-004", "David Wilson", "Cloud Infrastructure Bundle",
                    7500.00, "ACTIVE", "2025-04-05T11:45:00Z",
                    "Multi-year contract - annual billing", 5100.00, "SUP-CLOUD-019",
                    "INT-ORD-0004", "debug:order_pipeline=v2,routing=direct,tier=premium", "Created by portal|2025-04-05T11:45:00Z"),
            new Order("5", "ORD-005", "Eve Martinez", "Security Compliance Suite",
                    3200.00, "PENDING", "2025-05-18T16:30:00Z",
                    "Requires security team sign-off before activation", 2100.00, "SUP-SEC-033",
                    "INT-ORD-0005", "debug:order_pipeline=v2,routing=review", "Created by compliance-bot|2025-05-18T16:30:00Z")
    );

    @GetMapping
    public ResponseEntity<?> getOrders(
            @RequestHeader(value = "X-SB-Auth-Token", required = false) String authToken,
            @RequestParam(value = "pageSize", defaultValue = "20") int pageSize,
            @RequestParam(value = "pageStart", defaultValue = "0") int pageStart,
            @RequestParam(value = "status", required = false) String status,
            @RequestHeader Map<String, String> headers) {

        // Log all headers for verification
        System.out.println("=== GET /sb/orders - Headers ===");
        headers.forEach((key, value) -> System.out.println("  " + key + ": " + value));
        System.out.println("================================");

        if (authToken == null || authToken.isBlank()) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                    .body(Map.of("error", "Missing X-SB-Auth-Token header",
                                 "code", 401));
        }

        List<Order> result = MOCK_ORDERS;

        // Filter by status if provided
        if (status != null && !status.isBlank()) {
            result = result.stream()
                    .filter(o -> o.getStatus().equalsIgnoreCase(status))
                    .collect(Collectors.toList());
        }

        // Apply pagination
        int end = Math.min(pageStart + pageSize, result.size());
        if (pageStart < result.size()) {
            result = result.subList(pageStart, end);
        } else {
            result = Collections.emptyList();
        }

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("orders", result);
        response.put("totalCount", MOCK_ORDERS.size());
        response.put("pageSize", pageSize);
        response.put("pageStart", pageStart);

        return ResponseEntity.ok(response);
    }

    @GetMapping("/{orderId}")
    public ResponseEntity<?> getOrderById(
            @RequestHeader(value = "X-SB-Auth-Token", required = false) String authToken,
            @PathVariable("orderId") String orderId,
            @RequestHeader Map<String, String> headers) {

        System.out.println("=== GET /sb/orders/" + orderId + " - Headers ===");
        headers.forEach((key, value) -> System.out.println("  " + key + ": " + value));
        System.out.println("=================================================");

        if (authToken == null || authToken.isBlank()) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                    .body(Map.of("error", "Missing X-SB-Auth-Token header",
                                 "code", 401));
        }

        Optional<Order> order = MOCK_ORDERS.stream()
                .filter(o -> o.getOrderId().equalsIgnoreCase(orderId))
                .findFirst();

        if (order.isPresent()) {
            return ResponseEntity.ok(order.get());
        } else {
            return ResponseEntity.status(HttpStatus.NOT_FOUND)
                    .body(Map.of("error", "Order not found: " + orderId,
                                 "code", 404));
        }
    }

    @PostMapping
    public ResponseEntity<?> createOrder(
            @RequestHeader(value = "X-SB-Auth-Token", required = false) String authToken,
            @RequestBody Order orderRequest,
            @RequestHeader Map<String, String> headers) {

        System.out.println("=== POST /sb/orders - Headers ===");
        headers.forEach((key, value) -> System.out.println("  " + key + ": " + value));
        System.out.println("=================================");

        if (authToken == null || authToken.isBlank()) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                    .body(Map.of("error", "Missing X-SB-Auth-Token header",
                                 "code", 401));
        }

        // Generate fields and merge with request body
        String generatedId = "ORD-" + String.format("%03d", new Random().nextInt(900) + 100);
        orderRequest.setId(UUID.randomUUID().toString());
        if (orderRequest.getOrderId() == null || orderRequest.getOrderId().isBlank()) {
            orderRequest.setOrderId(generatedId);
        }
        if (orderRequest.getStatus() == null || orderRequest.getStatus().isBlank()) {
            orderRequest.setStatus("PENDING");
        }
        orderRequest.setCreatedAt(Instant.now().toString());
        orderRequest.setInternalId("INT-" + generatedId);
        orderRequest.setInternalNotes("Auto-created via SB API");
        orderRequest.setCostPrice(orderRequest.getAmount() * 0.65);
        orderRequest.setSupplierCode("SUP-AUTO-" + String.format("%03d", new Random().nextInt(999)));
        orderRequest.setDebugInfo("debug:order_pipeline=v2,routing=new,source=api");
        orderRequest.setAuditTrail("Created by api|" + Instant.now().toString());

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("order", orderRequest);
        response.put("processedBy", "mock-southbound-service");

        return ResponseEntity.status(HttpStatus.CREATED).body(response);
    }
}
