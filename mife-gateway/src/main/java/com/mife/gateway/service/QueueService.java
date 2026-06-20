package com.mife.gateway.service;

import org.springframework.http.HttpMethod;
import org.springframework.http.ResponseEntity;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;

import java.util.*;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.atomic.AtomicLong;

@Service
public class QueueService {

    private final GatewayService gatewayService;

    // Queue with capacity 5 to make it extremely easy to test queue-full rejection! (Req 8)
    private final BlockingQueue<QueuedRequest> requestQueue = new ArrayBlockingQueue<>(5);
    private final List<QueuedRequest> deadLetterQueue = new ArrayList<>();
    
    private final AtomicLong processedCount = new AtomicLong(0);
    private final AtomicLong rejectedCount = new AtomicLong(0);

    public QueueService(GatewayService gatewayService) {
        this.gatewayService = gatewayService;
    }

    public static class QueuedRequest {
        private final String queueId;
        private final String targetPath;
        private final HttpMethod method;
        private final Map<String, String> headers;
        private final Object body;
        private final long timestamp;

        public QueuedRequest(String targetPath, HttpMethod method, Map<String, String> headers, Object body) {
            this.queueId = "Q-" + UUID.randomUUID().toString().substring(0, 8);
            this.targetPath = targetPath;
            this.method = method;
            this.headers = headers;
            this.body = body;
            this.timestamp = System.currentTimeMillis();
        }

        public String getQueueId() { return queueId; }
        public String getTargetPath() { return targetPath; }
        public HttpMethod getMethod() { return method; }
        public Map<String, String> getHeaders() { return headers; }
        public Object getBody() { return body; }
        public long getTimestamp() { return timestamp; }
    }

    // Try to enqueue request, returns queueId if successful, empty if queue is full
    public Optional<String> enqueue(String targetPath, HttpMethod method, Map<String, String> headers, Object body) {
        QueuedRequest req = new QueuedRequest(targetPath, method, headers, body);
        if (requestQueue.offer(req)) {
            return Optional.of(req.getQueueId());
        } else {
            // Queue is full, send to DLQ (Dead Letter Queue - Requirement 8)
            deadLetterQueue.add(req);
            rejectedCount.incrementAndGet();
            return Optional.empty();
        }
    }

    // Background job processing the queue at a controlled rate (e.g. 1 request every 2 seconds)
    // This allows us to inspect the queue in-flight and see it drain!
    @Scheduled(fixedDelay = 2000)
    public void processQueue() {
        QueuedRequest req = requestQueue.poll();
        if (req != null) {
            System.out.println("Processing queued request: " + req.getQueueId() + " -> " + req.getTargetPath());
            try {
                ResponseEntity<?> response = gatewayService.forward(
                        req.getTargetPath(),
                        req.getMethod(),
                        req.getHeaders(),
                        Collections.emptyMap(),
                        req.getBody(),
                        false
                );
                System.out.println("Queued request " + req.getQueueId() + " processed. Southbound HTTP: " + response.getStatusCode());
                processedCount.incrementAndGet();
            } catch (Exception e) {
                System.err.println("Error processing queued request " + req.getQueueId() + ": " + e.getMessage());
                // In a production system, retry or send failed items to DLQ
                deadLetterQueue.add(req);
            }
        }
    }

    public Map<String, Object> getQueueStatus() {
        Map<String, Object> status = new LinkedHashMap<>();
        status.put("queueSize", requestQueue.size());
        status.put("queueCapacity", 5);
        status.put("processedRequests", processedCount.get());
        status.put("dlqSize", deadLetterQueue.size());
        status.put("totalRejected", rejectedCount.get());
        
        List<Map<String, Object>> activeRequests = new ArrayList<>();
        for (QueuedRequest req : requestQueue) {
            activeRequests.add(Map.of(
                "queueId", req.getQueueId(),
                "path", req.getTargetPath(),
                "ageMs", System.currentTimeMillis() - req.getTimestamp()
            ));
        }
        status.put("activeRequests", activeRequests);
        return status;
    }
}
