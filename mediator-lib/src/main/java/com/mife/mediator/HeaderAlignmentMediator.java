package com.mife.mediator;

import org.apache.synapse.MessageContext;
import org.apache.synapse.mediators.AbstractMediator;
import org.apache.synapse.core.axis2.Axis2MessageContext;

import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.Map;
import java.util.UUID;

/**
 * HeaderAlignmentMediator maps NB (northbound) headers to SB (southbound) headers,
 * adds required SB headers, and removes prohibited ones.
 *
 * <p>Configurable property: {@code profile} – either "external" or "internal".</p>
 */
public class HeaderAlignmentMediator extends AbstractMediator {

    private String profile = "external";

    /** No-arg constructor required by Synapse. */
    public HeaderAlignmentMediator() {
    }

    public void setProfile(String profile) {
        this.profile = profile;
    }

    public String getProfile() {
        return profile;
    }

    @Override
    public boolean mediate(MessageContext synCtx) {
        if (log.isDebugEnabled()) {
            log.debug("HeaderAlignmentMediator: Starting header alignment with profile=" + profile);
        }

        try {
            org.apache.axis2.context.MessageContext axis2Ctx =
                    ((Axis2MessageContext) synCtx).getAxis2MessageContext();

            @SuppressWarnings("unchecked")
            Map<String, Object> transportHeaders =
                    (Map<String, Object>) axis2Ctx.getProperty(
                            org.apache.axis2.context.MessageContext.TRANSPORT_HEADERS);

            if (transportHeaders == null) {
                log.warn("HeaderAlignmentMediator: No transport headers found, creating new map");
                transportHeaders = new java.util.TreeMap<>(String.CASE_INSENSITIVE_ORDER);
                axis2Ctx.setProperty(
                        org.apache.axis2.context.MessageContext.TRANSPORT_HEADERS, transportHeaders);
            }

            // --- Preserve / Generate X-Correlation-ID ---
            String correlationId = getHeaderValue(transportHeaders, "X-Correlation-ID");
            if (correlationId == null || correlationId.isEmpty()) {
                correlationId = UUID.randomUUID().toString();
                if (log.isDebugEnabled()) {
                    log.debug("HeaderAlignmentMediator: Generated X-Correlation-ID=" + correlationId);
                }
            }
            transportHeaders.put("X-Correlation-ID", correlationId);

            // --- Map X-Request-ID → X-SB-Request-Id ---
            String requestId = getHeaderValue(transportHeaders, "X-Request-ID");
            if (requestId != null && !requestId.isEmpty()) {
                transportHeaders.put("X-SB-Request-Id", requestId);
                transportHeaders.remove("X-Request-ID");
            }

            // --- Map X-Client-Name → X-SB-Source-System ---
            String clientName = getHeaderValue(transportHeaders, "X-Client-Name");
            if (clientName != null && !clientName.isEmpty()) {
                transportHeaders.put("X-SB-Source-System", clientName);
                transportHeaders.remove("X-Client-Name");
            }

            // --- Add required SB headers ---
            String timestamp = DateTimeFormatter.ISO_INSTANT.format(Instant.now().atOffset(ZoneOffset.UTC));
            transportHeaders.put("X-SB-Timestamp", timestamp);
            transportHeaders.put("X-SB-Gateway", "MIFE-POC");

            // --- Remove prohibited headers ---
            transportHeaders.remove("Cookie");
            transportHeaders.remove("X-Forwarded-For");
            transportHeaders.remove("X-Real-IP");
            transportHeaders.remove("Host");

            // --- Profile-specific headers ---
            if ("internal".equalsIgnoreCase(profile)) {
                transportHeaders.put("X-SB-Internal", "true");
            }

            if (log.isDebugEnabled()) {
                log.debug("HeaderAlignmentMediator: Header alignment completed. "
                        + "correlationId=" + correlationId + ", profile=" + profile);
            }

            return true;

        } catch (Exception e) {
            log.error("HeaderAlignmentMediator: Unexpected error during header alignment", e);
            // Don't block mediation on header alignment failure – log and proceed
            return true;
        }
    }

    /**
     * Gets a header value case-insensitively.
     */
    private String getHeaderValue(Map<String, Object> headers, String headerName) {
        Object value = headers.get(headerName);
        if (value != null) {
            return value.toString();
        }
        for (Map.Entry<String, Object> entry : headers.entrySet()) {
            if (entry.getKey().equalsIgnoreCase(headerName) && entry.getValue() != null) {
                return entry.getValue().toString();
            }
        }
        return null;
    }
}
