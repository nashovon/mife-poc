package com.mife.mediator;

import org.apache.synapse.MessageContext;
import org.apache.synapse.mediators.AbstractMediator;
import org.apache.synapse.commons.json.JsonUtil;
import org.apache.synapse.core.axis2.Axis2MessageContext;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;

/**
 * ResponseFilterMediator filters response body fields and headers based on
 * the configured profile.
 *
 * <p>For "external" profile, sensitive internal fields and debug headers are
 * removed from the response before returning to the NB client. For "internal"
 * profile, all fields pass through unchanged.</p>
 *
 * <p>Configurable property: {@code profile} – either "external" or "internal".</p>
 */
public class ResponseFilterMediator extends AbstractMediator {

    private String profile = "external";

    /** Fields to strip from external responses. */
    private static final Set<String> EXTERNAL_BLOCKED_FIELDS = new HashSet<>(Arrays.asList(
            "internalNotes",
            "costPrice",
            "supplierCode",
            "internalId",
            "debugInfo",
            "auditTrail"
    ));

    /** Response headers to strip for external profile. */
    private static final Set<String> EXTERNAL_BLOCKED_HEADERS = new HashSet<>(Arrays.asList(
            "X-SB-Internal-Trace",
            "X-SB-Debug"
    ));

    /** No-arg constructor required by Synapse. */
    public ResponseFilterMediator() {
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
            log.debug("ResponseFilterMediator: Filtering response with profile=" + profile);
        }

        try {
            // Internal profile: pass through everything
            if ("internal".equalsIgnoreCase(profile)) {
                if (log.isDebugEnabled()) {
                    log.debug("ResponseFilterMediator: Internal profile – no filtering applied.");
                }
                return true;
            }

            org.apache.axis2.context.MessageContext axis2Ctx =
                    ((Axis2MessageContext) synCtx).getAxis2MessageContext();

            // --- Filter response body ---
            filterResponseBody(axis2Ctx);

            // --- Filter response headers ---
            filterResponseHeaders(axis2Ctx);

            return true;

        } catch (Exception e) {
            log.error("ResponseFilterMediator: Unexpected error during response filtering", e);
            // Don't block the response on filter failure
            return true;
        }
    }

    /**
     * Parses the response JSON body and removes blocked fields.
     */
    private void filterResponseBody(org.apache.axis2.context.MessageContext axis2Ctx) {
        try {
            InputStream jsonStream = JsonUtil.getJsonPayload(axis2Ctx);
            if (jsonStream == null) {
                if (log.isDebugEnabled()) {
                    log.debug("ResponseFilterMediator: No JSON payload in response body");
                }
                return;
            }

            JsonElement rootElement = JsonParser.parseReader(
                    new InputStreamReader(jsonStream, StandardCharsets.UTF_8));

            boolean modified = false;

            if (rootElement.isJsonObject()) {
                modified = removeBlockedFields(rootElement.getAsJsonObject());
            } else if (rootElement.isJsonArray()) {
                modified = removeBlockedFieldsFromArray(rootElement.getAsJsonArray());
            }

            if (modified) {
                JsonUtil.newJsonPayload(axis2Ctx,
                        rootElement.toString(), true, true);
                if (log.isDebugEnabled()) {
                    log.debug("ResponseFilterMediator: Blocked fields removed from response body");
                }
            }

        } catch (Exception e) {
            log.error("ResponseFilterMediator: Error filtering response body", e);
        }
    }

    /**
     * Recursively removes blocked fields from a JSON object.
     */
    private boolean removeBlockedFields(JsonObject jsonObject) {
        boolean modified = false;

        for (String blockedField : EXTERNAL_BLOCKED_FIELDS) {
            if (jsonObject.has(blockedField)) {
                jsonObject.remove(blockedField);
                modified = true;
            }
        }

        // Recurse into nested objects and arrays
        for (String key : new HashSet<>(jsonObject.keySet())) {
            JsonElement value = jsonObject.get(key);
            if (value != null && value.isJsonObject()) {
                modified |= removeBlockedFields(value.getAsJsonObject());
            } else if (value != null && value.isJsonArray()) {
                modified |= removeBlockedFieldsFromArray(value.getAsJsonArray());
            }
        }

        return modified;
    }

    /**
     * Recursively removes blocked fields from elements in a JSON array.
     */
    private boolean removeBlockedFieldsFromArray(JsonArray jsonArray) {
        boolean modified = false;
        for (JsonElement element : jsonArray) {
            if (element.isJsonObject()) {
                modified |= removeBlockedFields(element.getAsJsonObject());
            } else if (element.isJsonArray()) {
                modified |= removeBlockedFieldsFromArray(element.getAsJsonArray());
            }
        }
        return modified;
    }

    /**
     * Removes blocked headers from the response transport headers.
     */
    private void filterResponseHeaders(org.apache.axis2.context.MessageContext axis2Ctx) {
        try {
            @SuppressWarnings("unchecked")
            Map<String, Object> transportHeaders =
                    (Map<String, Object>) axis2Ctx.getProperty(
                            org.apache.axis2.context.MessageContext.TRANSPORT_HEADERS);

            if (transportHeaders == null) {
                return;
            }

            for (String blockedHeader : EXTERNAL_BLOCKED_HEADERS) {
                if (transportHeaders.remove(blockedHeader) != null) {
                    if (log.isDebugEnabled()) {
                        log.debug("ResponseFilterMediator: Removed header " + blockedHeader);
                    }
                }
            }
        } catch (Exception e) {
            log.error("ResponseFilterMediator: Error filtering response headers", e);
        }
    }
}
