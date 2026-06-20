package com.mife.mediator;

import org.apache.synapse.MessageContext;
import org.apache.synapse.mediators.AbstractMediator;
import org.apache.synapse.commons.json.JsonUtil;
import org.apache.synapse.core.axis2.Axis2MessageContext;
import org.apache.axis2.Constants;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

/**
 * ParameterAlignmentMediator transforms NB (northbound) query parameters and
 * request body fields into their SB (southbound) equivalents.
 *
 * <p>Supports API-specific transformations for: orders, customers, payments.</p>
 *
 * <p>Configurable property: {@code apiName} – the API being mediated.</p>
 */
public class ParameterAlignmentMediator extends AbstractMediator {

    private String apiName;

    private static final Map<String, String> ORDER_STATUS_MAP = new HashMap<>();

    static {
        ORDER_STATUS_MAP.put("active", "ACTIVE_STATUS");
        ORDER_STATUS_MAP.put("pending", "PENDING_STATUS");
        ORDER_STATUS_MAP.put("completed", "COMPLETED_STATUS");
    }

    /** No-arg constructor required by Synapse. */
    public ParameterAlignmentMediator() {
    }

    public void setApiName(String apiName) {
        this.apiName = apiName;
    }

    public String getApiName() {
        return apiName;
    }

    @Override
    public boolean mediate(MessageContext synCtx) {
        if (log.isDebugEnabled()) {
            log.debug("ParameterAlignmentMediator: Starting parameter alignment for apiName=" + apiName);
        }

        try {
            if (apiName == null || apiName.isEmpty()) {
                log.warn("ParameterAlignmentMediator: apiName is not configured");
                return true;
            }

            switch (apiName.toLowerCase()) {
                case "orders":
                    return mediateOrders(synCtx);
                case "customers":
                    return mediateCustomers(synCtx);
                case "payments":
                    return mediatePayments(synCtx);
                default:
                    if (log.isDebugEnabled()) {
                        log.debug("ParameterAlignmentMediator: No transformation rules for apiName=" + apiName);
                    }
                    return true;
            }

        } catch (Exception e) {
            log.error("ParameterAlignmentMediator: Unexpected error during parameter alignment", e);
            return true;
        }
    }

    /**
     * Orders API: path rewrite, status mapping, pagination defaults.
     */
    private boolean mediateOrders(MessageContext synCtx) {
        // Extract query parameters from the URL
        String restUrlPostfix = (String) synCtx.getProperty("REST_URL_POSTFIX");
        Map<String, String> queryParams = parseQueryParams(restUrlPostfix);

        // orderId → path rewrite to /sb/orders/{orderId}
        String orderId = queryParams.get("orderId");
        if (orderId != null && !orderId.isEmpty()) {
            String sbUri = "/sb/orders/" + orderId;
            synCtx.setProperty("SB_URI_SUFFIX", sbUri);
            queryParams.remove("orderId");
            if (log.isDebugEnabled()) {
                log.debug("ParameterAlignmentMediator: Path rewrite to " + sbUri);
            }
        }

        // status mapping
        String status = queryParams.get("status");
        if (status != null) {
            String mappedStatus = ORDER_STATUS_MAP.getOrDefault(status.toLowerCase(), status);
            queryParams.put("status", mappedStatus);
        }

        // Pagination defaults
        if (!queryParams.containsKey("limit")) {
            queryParams.put("limit", "20");
        }
        if (!queryParams.containsKey("offset")) {
            queryParams.put("offset", "0");
        }

        // Map limit → pageSize, offset → pageStart
        String limit = queryParams.remove("limit");
        String offset = queryParams.remove("offset");
        if (limit != null) {
            queryParams.put("pageSize", limit);
        }
        if (offset != null) {
            queryParams.put("pageStart", offset);
        }

        // Rebuild query string and set back
        String newQueryString = buildQueryString(queryParams);
        synCtx.setProperty("REST_URL_POSTFIX", newQueryString);

        return true;
    }

    /**
     * Customers API: include_details → detailLevel mapping.
     */
    private boolean mediateCustomers(MessageContext synCtx) {
        String restUrlPostfix = (String) synCtx.getProperty("REST_URL_POSTFIX");
        Map<String, String> queryParams = parseQueryParams(restUrlPostfix);

        String includeDetails = queryParams.get("include_details");
        String detailLevel;
        if ("true".equalsIgnoreCase(includeDetails)) {
            detailLevel = "FULL";
        } else if ("false".equalsIgnoreCase(includeDetails)) {
            detailLevel = "SUMMARY";
        } else {
            detailLevel = "SUMMARY"; // default
        }

        queryParams.remove("include_details");
        queryParams.put("detailLevel", detailLevel);

        // Rebuild query string
        String basePath = extractBasePath(restUrlPostfix);
        String newQueryString = basePath + buildQueryString(queryParams);
        synCtx.setProperty("REST_URL_POSTFIX", newQueryString);

        return true;
    }

    /**
     * Payments API: body JSON transformations.
     */
    private boolean mediatePayments(MessageContext synCtx) {
        try {
            org.apache.axis2.context.MessageContext axis2Ctx =
                    ((Axis2MessageContext) synCtx).getAxis2MessageContext();

            // Read the JSON payload
            InputStream jsonStream = JsonUtil.getJsonPayload(axis2Ctx);
            if (jsonStream == null) {
                log.warn("ParameterAlignmentMediator: No JSON payload found for payments API");
                return true;
            }

            JsonElement rootElement = JsonParser.parseReader(
                    new InputStreamReader(jsonStream, StandardCharsets.UTF_8));

            if (!rootElement.isJsonObject()) {
                log.warn("ParameterAlignmentMediator: Payments payload is not a JSON object");
                return true;
            }

            JsonObject jsonBody = rootElement.getAsJsonObject();
            boolean modified = false;

            // amount → ensure string with 2 decimal places
            if (jsonBody.has("amount")) {
                JsonElement amountEl = jsonBody.get("amount");
                String amountStr;
                if (amountEl.isJsonPrimitive()) {
                    if (amountEl.getAsJsonPrimitive().isNumber()) {
                        amountStr = String.format("%.2f", amountEl.getAsDouble());
                    } else {
                        // It's already a string – parse and reformat
                        try {
                            double amountVal = Double.parseDouble(amountEl.getAsString());
                            amountStr = String.format("%.2f", amountVal);
                        } catch (NumberFormatException e) {
                            amountStr = amountEl.getAsString();
                        }
                    }
                    jsonBody.addProperty("amount", amountStr);
                    modified = true;
                }
            }

            // currency → uppercase
            if (jsonBody.has("currency")) {
                String currency = jsonBody.get("currency").getAsString();
                jsonBody.addProperty("currency", currency.toUpperCase());
                modified = true;
            }

            // Add processedBy field
            jsonBody.addProperty("processedBy", "MIFE-GATEWAY");
            modified = true;

            if (modified) {
                // Write the modified JSON back
                JsonUtil.newJsonPayload(axis2Ctx,
                        jsonBody.toString(), true, true);
            }

        } catch (Exception e) {
            log.error("ParameterAlignmentMediator: Error processing payments body", e);
        }

        return true;
    }

    /**
     * Parses query parameters from a URL postfix string.
     */
    private Map<String, String> parseQueryParams(String urlPostfix) {
        Map<String, String> params = new java.util.LinkedHashMap<>();
        if (urlPostfix == null || urlPostfix.isEmpty()) {
            return params;
        }
        int queryStart = urlPostfix.indexOf('?');
        if (queryStart < 0) {
            return params;
        }
        String queryString = urlPostfix.substring(queryStart + 1);
        String[] pairs = queryString.split("&");
        for (String pair : pairs) {
            if (pair.isEmpty()) {
                continue;
            }
            int eqIdx = pair.indexOf('=');
            if (eqIdx > 0) {
                String key = pair.substring(0, eqIdx);
                String value = eqIdx < pair.length() - 1 ? pair.substring(eqIdx + 1) : "";
                params.put(key, value);
            } else {
                params.put(pair, "");
            }
        }
        return params;
    }

    /**
     * Extracts the base path (before '?') from a URL postfix.
     */
    private String extractBasePath(String urlPostfix) {
        if (urlPostfix == null) {
            return "";
        }
        int queryStart = urlPostfix.indexOf('?');
        if (queryStart < 0) {
            return urlPostfix;
        }
        return urlPostfix.substring(0, queryStart);
    }

    /**
     * Builds a query string from a map of parameters.
     */
    private String buildQueryString(Map<String, String> params) {
        if (params.isEmpty()) {
            return "";
        }
        StringBuilder sb = new StringBuilder("?");
        boolean first = true;
        for (Map.Entry<String, String> entry : params.entrySet()) {
            if (!first) {
                sb.append("&");
            }
            sb.append(entry.getKey());
            if (entry.getValue() != null && !entry.getValue().isEmpty()) {
                sb.append("=").append(entry.getValue());
            }
            first = false;
        }
        return sb.toString();
    }
}
