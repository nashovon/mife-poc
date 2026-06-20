package com.mife.gateway.controller.external;

import com.mife.gateway.service.QueueService;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import jakarta.servlet.http.HttpServletRequest;
import java.util.HashMap;
import java.util.Map;
import java.util.Optional;

@RestController
@RequestMapping("/external/v1/bulk-orders")
public class ExternalBulkOrderController {

    private final QueueService queueService;

    public ExternalBulkOrderController(QueueService queueService) {
        this.queueService = queueService;
    }

    @PostMapping
    public ResponseEntity<?> submitBulkOrder(
            @RequestBody Object body,
            HttpServletRequest request) {

        Map<String, String> headers = getHeadersMap(request);

        // Queue behavior: enqueue request (Req 7 & 8)
        Optional<String> queueId = queueService.enqueue("/sb/orders", HttpMethod.POST, headers, body);

        if (queueId.isPresent()) {
            return ResponseEntity.status(HttpStatus.ACCEPTED)
                    .body(Map.of(
                            "status", "QUEUED",
                            "message", "Request accepted and queued for processing",
                            "queueId", queueId.get()
                    ));
        } else {
            // Queue is full, return clear rejection response
            return ResponseEntity.status(HttpStatus.SERVICE_UNAVAILABLE)
                    .body(Map.of(
                            "error", "QUEUE_FULL",
                            "message", "Request queue is full. Request rejected or sent to DLQ."
                    ));
        }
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
