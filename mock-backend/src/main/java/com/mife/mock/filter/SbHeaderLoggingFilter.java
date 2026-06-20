package com.mife.mock.filter;

import jakarta.servlet.*;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;

import java.io.IOException;
import java.util.Collections;
import java.util.Enumeration;

@Component
@Order(1)
public class SbHeaderLoggingFilter implements Filter {

    @Override
    public void doFilter(ServletRequest request, ServletResponse response, FilterChain chain)
            throws IOException, ServletException {

        if (request instanceof HttpServletRequest httpRequest) {
            String method = httpRequest.getMethod();
            String uri = httpRequest.getRequestURI();
            String queryString = httpRequest.getQueryString();
            String fullPath = uri + (queryString != null ? "?" + queryString : "");

            System.out.println("╔══════════════════════════════════════════════════════════════");
            System.out.println("║ [SB Header Filter] " + method + " " + fullPath);
            System.out.println("╠══════════════════════════════════════════════════════════════");

            Enumeration<String> headerNames = httpRequest.getHeaderNames();
            boolean hasSbHeaders = false;

            while (headerNames.hasMoreElements()) {
                String headerName = headerNames.nextElement();
                String lowerName = headerName.toLowerCase();
                if (lowerName.startsWith("x-sb-") || lowerName.equals("x-correlation-id")) {
                    hasSbHeaders = true;
                    String formattedName = headerName;
                    if (lowerName.equals("x-sb-auth-token")) formattedName = "X-SB-Auth-Token";
                    else if (lowerName.equals("x-sb-client-id")) formattedName = "X-SB-Client-Id";
                    else if (lowerName.equals("x-sb-request-id")) formattedName = "X-SB-Request-Id";
                    else if (lowerName.equals("x-sb-source-system")) formattedName = "X-SB-Source-System";
                    else if (lowerName.equals("x-sb-timestamp")) formattedName = "X-SB-Timestamp";
                    else if (lowerName.equals("x-sb-gateway")) formattedName = "X-SB-Gateway";
                    else if (lowerName.equals("x-sb-internal")) formattedName = "X-SB-Internal";
                    else if (lowerName.equals("x-correlation-id")) formattedName = "X-Correlation-ID";

                    Enumeration<String> values = httpRequest.getHeaders(headerName);
                    while (values.hasMoreElements()) {
                        System.out.println("║   " + formattedName + ": " + values.nextElement());
                    }
                }
            }

            if (!hasSbHeaders) {
                System.out.println("║   (No X-SB-* headers found)");
            }

            System.out.println("╚══════════════════════════════════════════════════════════════");
            System.out.flush();
        }

        chain.doFilter(request, response);
    }
}
