package com.mife.gateway.controller.external;

import com.mife.gateway.service.GatewayService;
import org.springframework.http.HttpMethod;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import jakarta.servlet.http.HttpServletRequest;
import java.util.HashMap;
import java.util.Map;

@RestController
@RequestMapping("/external/v1/customers")
public class ExternalCustomerController {

    private final GatewayService gatewayService;

    public ExternalCustomerController(GatewayService gatewayService) {
        this.gatewayService = gatewayService;
    }

    @GetMapping("/{id}")
    public ResponseEntity<?> getCustomer(
            @PathVariable String id,
            @RequestParam(required = false) String include_details,
            HttpServletRequest request) {

        Map<String, String> headers = getHeadersMap(request);

        // Parameter Alignment: include_details -> detailLevel
        Map<String, String> queryParams = new HashMap<>();
        String detailLevel = "SUMMARY";
        if ("true".equalsIgnoreCase(include_details)) {
            detailLevel = "FULL";
        }
        queryParams.put("detailLevel", detailLevel);

        return gatewayService.forward("/sb/customers/" + id, HttpMethod.GET, headers, queryParams, null, false);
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
