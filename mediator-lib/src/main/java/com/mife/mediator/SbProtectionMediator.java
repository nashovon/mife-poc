package com.mife.mediator;

import org.apache.synapse.MessageContext;
import org.apache.synapse.mediators.AbstractMediator;
import org.apache.synapse.commons.json.JsonUtil;
import org.apache.synapse.core.axis2.Axis2MessageContext;
import org.apache.axis2.Constants;

import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Semaphore;

/**
 * SbProtectionMediator protects the SB (southbound) backend from overload
 * by using per-API semaphores to limit concurrency.
 *
 * <p>Two modes are supported:</p>
 * <ul>
 *   <li><b>reject</b>: Returns HTTP 503 immediately if the backend is at capacity.</li>
 *   <li><b>queue</b>: Flags the request for routing to a message store (handled by MI sequence).</li>
 * </ul>
 *
 * <p>Configurable properties: {@code maxConcurrent} (default 10), {@code mode}, {@code apiName}.</p>
 */
public class SbProtectionMediator extends AbstractMediator {

    private int maxConcurrent = 10;
    private String mode = "reject";
    private String apiName;

    /** Shared semaphore map – keyed by apiName, shared across all instances. */
    private static final ConcurrentHashMap<String, Semaphore> SEMAPHORE_MAP = new ConcurrentHashMap<>();

    /** No-arg constructor required by Synapse. */
    public SbProtectionMediator() {
    }

    public void setMaxConcurrent(int maxConcurrent) {
        this.maxConcurrent = maxConcurrent;
    }

    public int getMaxConcurrent() {
        return maxConcurrent;
    }

    public void setMode(String mode) {
        this.mode = mode;
    }

    public String getMode() {
        return mode;
    }

    public void setApiName(String apiName) {
        this.apiName = apiName;
    }

    public String getApiName() {
        return apiName;
    }

    /**
     * Gets or creates the semaphore for the given API.
     * Note: if maxConcurrent changes between deployments, the old semaphore is still used.
     * A restart of MI will reset the static map.
     */
    private Semaphore getSemaphore() {
        return SEMAPHORE_MAP.computeIfAbsent(apiName,
                k -> new Semaphore(maxConcurrent, true));
    }

    @Override
    public boolean mediate(MessageContext synCtx) {
        if (log.isDebugEnabled()) {
            log.debug("SbProtectionMediator: Checking concurrency for apiName=" + apiName
                    + ", mode=" + mode + ", maxConcurrent=" + maxConcurrent);
        }

        if (apiName == null || apiName.isEmpty()) {
            log.warn("SbProtectionMediator: apiName is not configured, skipping protection");
            return true;
        }

        try {
            Semaphore semaphore = getSemaphore();
            boolean acquired = semaphore.tryAcquire();

            if (acquired) {
                synCtx.setProperty("SB_PERMIT_ACQUIRED", "true");
                if (log.isDebugEnabled()) {
                    log.debug("SbProtectionMediator: Permit acquired for apiName=" + apiName
                            + ". Available permits=" + semaphore.availablePermits());
                }
                return true;
            }

            // Permit not acquired
            if ("queue".equalsIgnoreCase(mode)) {
                // Queue mode: flag for message store routing
                synCtx.setProperty("MIFE_QUEUE_REQUEST", "true");
                if (log.isDebugEnabled()) {
                    log.debug("SbProtectionMediator: Backend at capacity for apiName=" + apiName
                            + ". Flagging for queue.");
                }
                return true;
            }

            // Reject mode: return 503
            log.warn("SbProtectionMediator: Backend at capacity for apiName=" + apiName
                    + ". Rejecting request.");
            return setOverloadResponse(synCtx);

        } catch (Exception e) {
            log.error("SbProtectionMediator: Unexpected error", e);
            // On error, allow the request through to avoid blocking legitimate traffic
            return true;
        }
    }

    /**
     * Sets an HTTP 503 overload response.
     */
    private boolean setOverloadResponse(MessageContext synCtx) {
        try {
            org.apache.axis2.context.MessageContext axis2Ctx =
                    ((Axis2MessageContext) synCtx).getAxis2MessageContext();

            axis2Ctx.setProperty(Constants.Configuration.MESSAGE_TYPE, "application/json");
            axis2Ctx.setProperty(Constants.Configuration.CONTENT_TYPE, "application/json");
            axis2Ctx.setProperty("HTTP_SC", 503);

            String jsonPayload = "{\"error\":\"SB_OVERLOADED\","
                    + "\"message\":\"Backend system is at capacity. Please retry later.\"}";
            JsonUtil.newJsonPayload(axis2Ctx, jsonPayload, true, true);

            synCtx.setProperty("RESPONSE", "true");
            synCtx.setProperty("NO_ENTITY_BODY", "false");
            synCtx.setTo(null);
        } catch (Exception e) {
            log.error("SbProtectionMediator: Error setting overload response", e);
        }
        return false;
    }

    /**
     * Provides package-level access to the semaphore map for the release mediator.
     */
    static ConcurrentHashMap<String, Semaphore> getSemaphoreMap() {
        return SEMAPHORE_MAP;
    }
}
