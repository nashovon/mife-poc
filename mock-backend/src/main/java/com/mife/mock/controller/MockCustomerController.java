package com.mife.mock.controller;

import com.mife.mock.model.Customer;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;
import java.util.List;

@RestController
@RequestMapping("/sb/customers")
public class MockCustomerController {

    private static final List<Customer> MOCK_CUSTOMERS = List.of(
            new Customer("1", "CUST-001", "Alice Johnson", "alice.johnson@techcorp.com",
                    "+1-555-0101", "GOLD", "FULL",
                    "VIP customer since 2020 - direct escalation path to VP Sales",
                    "INT-CUST-0001", 50000.00,
                    "debug:customer_lookup=cache_hit,tier_engine=v3"),
            new Customer("2", "CUST-002", "Bob Smith", "bob.smith@dataworks.io",
                    "+1-555-0102", "SILVER", "FULL",
                    "Potential upgrade candidate Q3 - sales team notified",
                    "INT-CUST-0002", 25000.00,
                    "debug:customer_lookup=db_query,tier_engine=v3"),
            new Customer("3", "CUST-003", "Carol Davis", "carol.davis@analytics.co",
                    "+1-555-0103", "GOLD", "FULL",
                    "Multi-product customer - cross-sell opportunity flagged",
                    "INT-CUST-0003", 75000.00,
                    "debug:customer_lookup=cache_hit,tier_engine=v3"),
            new Customer("4", "CUST-004", "David Wilson", "david.wilson@cloudserv.net",
                    "+1-555-0104", "BRONZE", "FULL",
                    "New customer - 90-day trial period active",
                    "INT-CUST-0004", 10000.00,
                    "debug:customer_lookup=db_query,tier_engine=v3"),
            new Customer("5", "CUST-005", "Eve Martinez", "eve.martinez@secureops.com",
                    "+1-555-0105", "GOLD", "FULL",
                    "Enterprise agreement - custom SLA terms apply",
                    "INT-CUST-0005", 100000.00,
                    "debug:customer_lookup=cache_hit,tier_engine=v3")
    );

    @GetMapping("/{customerId}")
    public ResponseEntity<?> getCustomer(
            @RequestHeader(value = "X-SB-Auth-Token", required = false) String authToken,
            @PathVariable("customerId") String customerId,
            @RequestParam(value = "detailLevel", defaultValue = "SUMMARY") String detailLevel,
            @RequestHeader Map<String, String> headers) {

        System.out.println("=== GET /sb/customers/" + customerId + " - Headers ===");
        headers.forEach((key, value) -> System.out.println("  " + key + ": " + value));
        System.out.println("=====================================================");

        if (authToken == null || authToken.isBlank()) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                    .body(Map.of("error", "Missing X-SB-Auth-Token header",
                                 "code", 401));
        }

        Optional<Customer> customerOpt = MOCK_CUSTOMERS.stream()
                .filter(c -> c.getCustomerId().equalsIgnoreCase(customerId))
                .findFirst();

        if (customerOpt.isEmpty()) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND)
                    .body(Map.of("error", "Customer not found: " + customerId,
                                 "code", 404));
        }

        Customer customer = customerOpt.get();

        if ("SUMMARY".equalsIgnoreCase(detailLevel)) {
            // Return basic fields only (but still include internal fields —
            // MI ResponseFilterMediator handles stripping internal fields for external consumers)
            Map<String, Object> summary = new LinkedHashMap<>();
            summary.put("id", customer.getId());
            summary.put("customerId", customer.getCustomerId());
            summary.put("name", customer.getName());
            summary.put("tier", customer.getTier());
            summary.put("detailLevel", "SUMMARY");
            // Internal fields still included — MI strips them
            summary.put("internalNotes", customer.getInternalNotes());
            summary.put("internalId", customer.getInternalId());
            summary.put("creditLimit", customer.getCreditLimit());
            summary.put("debugInfo", customer.getDebugInfo());
            return ResponseEntity.ok(summary);
        }

        // FULL detail — return complete customer object with all fields
        customer.setDetailLevel("FULL");
        return ResponseEntity.ok(customer);
    }
}
