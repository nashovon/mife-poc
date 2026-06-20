package com.mife.mediator;

import org.apache.synapse.MessageContext;
import org.apache.synapse.mediators.AbstractMediator;
import org.apache.synapse.commons.json.JsonUtil;
import org.apache.synapse.core.axis2.Axis2MessageContext;
import org.apache.axis2.Constants;

import io.github.bucket4j.Bandwidth;
import io.github.bucket4j.Bucket;
import io.github.bucket4j.ConsumptionProbe;

import java.time.Duration;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * RateLimitMediator provides per-consumer, per-API rate limiting at the MI level,
 * supplementing APIM-level throttling for finer-grained control.
 *
 * <p>Uses Bucket4j token-bucket algorithm. Each consumer+API combination gets
 * its own bucket.</p>
 *
 * <p>Configurable properties: {@code maxRequests}, {@code windowSeconds}, {@code apiIdentifier}.</p>
 */
public class RateLimitMediator extends AbstractMediator {

    private int maxRequests = 100;
    private int windowSeconds = 60;
    private String apiIdentifier;

    /** Shared bucket map – keyed by apiIdentifier + ':' + clientId. */
    private static final ConcurrentHashMap<String, Bucket> BUCKET_MAP = new ConcurrentHashMap<>();

    /** No-arg constructor required by Synapse. */
    public RateLimitMediator() {
    }

    public void setMaxRequests(int maxRequests) {
        this.maxRequests = maxRequests;
    }

    public int getMaxRequests() {
        return maxRequests;
    }

    public void setWindowSeconds(int windowSeconds) {
        this.windowSeconds = windowSeconds;
    }

    public int getWindowSeconds() {
        return windowSeconds;
    }

    public void setApiIdentifier(String apiIdentifier) {
        this.apiIdentifier = apiIdentifier;
    }

    public String getApiIdentifier() {
        return apiIdentifier;
    }

    @Override
    public boolean mediate(MessageContext synCtx) {
        if (log.isDebugEnabled()) {
            log.debug("RateLimitMediator: Checking rate limit for apiIdentifier=" + apiIdentifier
                    + ", maxRequests=" + maxRequests + ", windowSeconds=" + windowSeconds);
        }

        if (apiIdentifier == null || apiIdentifier.isEmpty()) {
            log.warn("RateLimitMediator: apiIdentifier is not configured, skipping rate limit");
            return true;
        }

        try {
            // Determine client identity
            String clientId = resolveClientId(synCtx);
            String bucketKey = apiIdentifier + ":" + clientId;

            // Get or create bucket
            Bucket bucket = BUCKET_MAP.computeIfAbsent(bucketKey, k -> createBucket());

            // Try to consume a token
            ConsumptionProbe probe = bucket.tryConsumeAndReturnRemaining(1);

            if (probe.isConsumed()) {
                if (log.isDebugEnabled()) {
                    log.debug("RateLimitMediator: Request allowed for key=" + bucketKey
                            + ". Remaining tokens=" + probe.getRemainingTokens());
                }
                return true;
            }

            // Rate limit exceeded
            long retryAfterNanos = probe.getNanosToWaitForRefill();
            long retryAfterSeconds = Math.max(1, (retryAfterNanos / 1_000_000_000L) + 1);

            log.warn("RateLimitMediator: Rate limit exceeded for key=" + bucketKey
                    + ". Retry after " + retryAfterSeconds + " seconds.");

            return setRateLimitResponse(synCtx, retryAfterSeconds);

        } catch (Exception e) {
            log.error("RateLimitMediator: Unexpected error during rate limiting", e);
            // On error, allow the request through
            return true;
        }
    }

    /**
     * Creates a new token bucket with the configured limits.
     */
    private Bucket createBucket() {
        Bandwidth limit = Bandwidth.builder()
                .capacity(maxRequests)
                .refillGreedy(maxRequests, Duration.ofSeconds(windowSeconds))
                .build();
        return Bucket.builder()
                .addLimit(limit)
                .build();
    }

    /**
     * Resolves the client identity from headers or falls back to IP.
     */
    private String resolveClientId(MessageContext synCtx) {
        try {
            org.apache.axis2.context.MessageContext axis2Ctx =
                    ((Axis2MessageContext) synCtx).getAxis2MessageContext();

            @SuppressWarnings("unchecked")
            Map<String, Object> transportHeaders =
                    (Map<String, Object>) axis2Ctx.getProperty(
                            org.apache.axis2.context.MessageContext.TRANSPORT_HEADERS);

            if (transportHeaders != null) {
                // Try X-SB-Client-Id first (set by TokenAlignmentMediator)
                Object clientId = transportHeaders.get("X-SB-Client-Id");
                if (clientId != null && !clientId.toString().isEmpty()) {
                    return clientId.toString();
                }
            }

            // Fallback to remote IP
            String remoteAddr = (String) axis2Ctx.getProperty("REMOTE_ADDR");
            if (remoteAddr != null && !remoteAddr.isEmpty()) {
                return remoteAddr;
            }

        } catch (Exception e) {
            log.warn("RateLimitMediator: Error resolving client ID, using 'unknown'", e);
        }

        return "unknown";
    }

    /**
     * Sets an HTTP 429 rate-limited response.
     */
    private boolean setRateLimitResponse(MessageContext synCtx, long retryAfterSeconds) {
        try {
            org.apache.axis2.context.MessageContext axis2Ctx =
                    ((Axis2MessageContext) synCtx).getAxis2MessageContext();

            axis2Ctx.setProperty(Constants.Configuration.MESSAGE_TYPE, "application/json");
            axis2Ctx.setProperty(Constants.Configuration.CONTENT_TYPE, "application/json");
            axis2Ctx.setProperty("HTTP_SC", 429);

            String jsonPayload = "{\"error\":\"RATE_LIMITED\","
                    + "\"message\":\"Rate limit exceeded. Max " + maxRequests
                    + " requests per " + windowSeconds + " seconds.\","
                    + "\"retryAfterSeconds\":" + retryAfterSeconds + "}";
            JsonUtil.newJsonPayload(axis2Ctx, jsonPayload, true, true);

            // Set Retry-After header
            @SuppressWarnings("unchecked")
            Map<String, Object> transportHeaders =
                    (Map<String, Object>) axis2Ctx.getProperty(
                            org.apache.axis2.context.MessageContext.TRANSPORT_HEADERS);
            if (transportHeaders != null) {
                transportHeaders.put("Retry-After", String.valueOf(retryAfterSeconds));
            }

            synCtx.setProperty("RESPONSE", "true");
            synCtx.setProperty("NO_ENTITY_BODY", "false");
            synCtx.setTo(null);
        } catch (Exception e) {
            log.error("RateLimitMediator: Error setting rate limit response", e);
        }
        return false;
    }
}
