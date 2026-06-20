package com.mife.gateway.controller.internal;

import com.mife.gateway.service.QueueService;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/internal/v1/queue")
public class InternalQueueController {

    private final QueueService queueService;

    public InternalQueueController(QueueService queueService) {
        this.queueService = queueService;
    }

    @GetMapping("/status")
    public ResponseEntity<?> getQueueStatus() {
        return ResponseEntity.ok(queueService.getQueueStatus());
    }
}
