package com.mife.gateway.service;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.http.*;
import org.springframework.stereotype.Service;
import org.springframework.web.client.RestTemplate;
import org.w3c.dom.Document;
import org.w3c.dom.NodeList;

import javax.xml.parsers.DocumentBuilder;
import javax.xml.parsers.DocumentBuilderFactory;
import javax.xml.xpath.XPath;
import javax.xml.xpath.XPathConstants;
import javax.xml.xpath.XPathFactory;
import java.io.ByteArrayInputStream;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.UUID;

@Service
public class SoapRestTransformService {

    private final RestTemplate restTemplate = new RestTemplate();
    private final ObjectMapper mapper = new ObjectMapper();
    private static final String MOCK_BACKEND_URL = "http://localhost:8080";

    // Requirement 10: SOAP to REST
    public ResponseEntity<String> handleSoapToRest(String soapXml, String sbToken) {
        try {
            // 1. Extract values from SOAP body
            DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
            factory.setNamespaceAware(true);
            DocumentBuilder builder = factory.newDocumentBuilder();
            Document doc = builder.parse(new ByteArrayInputStream(soapXml.getBytes(StandardCharsets.UTF_8)));

            XPath xpath = XPathFactory.newInstance().newXPath();
            // Simple xpath mapping to extract orderId
            NodeList nodes = (NodeList) xpath.evaluate("//*[local-name()='orderId']", doc, XPathConstants.NODESET);
            String orderId = (nodes.getLength() > 0) ? nodes.item(0).getTextContent() : "";

            if (orderId.isBlank()) {
                return ResponseEntity.badRequest().body("SOAP body is missing orderId");
            }

            // 2. Call REST SB service
            HttpHeaders headers = new HttpHeaders();
            headers.set("X-SB-Auth-Token", sbToken);
            headers.set("X-SB-Source-System", "MIFE-SOAP-GATEWAY");
            headers.setContentType(MediaType.APPLICATION_JSON);
            headers.setAccept(java.util.Collections.singletonList(MediaType.APPLICATION_JSON));

            HttpEntity<Void> entity = new HttpEntity<>(headers);
            ResponseEntity<String> restResponse = restTemplate.exchange(
                    MOCK_BACKEND_URL + "/sb/orders/" + orderId,
                    HttpMethod.GET,
                    entity,
                    String.class
            );

            // 3. Convert REST SB response back to SOAP response
            if (restResponse.getStatusCode() == HttpStatus.OK && restResponse.getBody() != null) {
                Map<?, ?> responseMap = mapper.readValue(restResponse.getBody(), Map.class);
                String soapResponse = buildSoapResponse(responseMap);

                HttpHeaders responseHeaders = new HttpHeaders();
                responseHeaders.setContentType(MediaType.TEXT_XML);
                return new ResponseEntity<>(soapResponse, responseHeaders, HttpStatus.OK);
            } else {
                return ResponseEntity.status(restResponse.getStatusCode()).body(restResponse.getBody());
            }

        } catch (Exception e) {
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .body(buildFaultEnvelope("SOAP_TRANSFORM_ERROR", e.getMessage()));
        }
    }

    // Requirement 11: REST to SOAP
    @SuppressWarnings("unchecked")
    public ResponseEntity<String> handleRestToSoap(String jsonRequest, String sbToken) {
        try {
            // 1. Parse REST request
            Map<String, Object> requestMap = mapper.readValue(jsonRequest, Map.class);
            String orderId = (String) requestMap.get("orderId");
            String amount = String.valueOf(requestMap.get("amount"));
            String currency = ((String) requestMap.getOrDefault("currency", "USD")).toUpperCase();
            String description = (String) requestMap.getOrDefault("description", "REST payment request");

            // 2. Convert REST request to SOAP envelope for SB
            String soapRequestEnvelope = buildSoapRequestEnvelope(orderId, amount, currency, description);

            // 3. Call SOAP SB service (mock backend endpoint)
            HttpHeaders headers = new HttpHeaders();
            headers.set("X-SB-Auth-Token", sbToken);
            headers.set("X-SB-Source-System", "MIFE-REST-GATEWAY");
            headers.setContentType(MediaType.TEXT_XML);
            headers.set("SOAPAction", "\"ProcessPayment\"");

            HttpEntity<String> entity = new HttpEntity<>(soapRequestEnvelope, headers);
            ResponseEntity<String> soapResponse = restTemplate.exchange(
                    MOCK_BACKEND_URL + "/sb/soap/payments",
                    HttpMethod.POST,
                    entity,
                    String.class
            );

            // 4. Convert SOAP SB response back to REST/JSON response
            if (soapResponse.getStatusCode() == HttpStatus.OK && soapResponse.getBody() != null) {
                DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
                factory.setNamespaceAware(true);
                DocumentBuilder builder = factory.newDocumentBuilder();
                Document doc = builder.parse(new ByteArrayInputStream(soapResponse.getBody().getBytes(StandardCharsets.UTF_8)));

                XPath xpath = XPathFactory.newInstance().newXPath();
                String transactionId = xpath.evaluate("//*[local-name()='transactionId']", doc);
                String status = xpath.evaluate("//*[local-name()='status']", doc);
                String message = xpath.evaluate("//*[local-name()='message']", doc);

                Map<String, String> jsonResponseMap = Map.of(
                        "transactionId", transactionId,
                        "status", status,
                        "message", message
                );

                HttpHeaders responseHeaders = new HttpHeaders();
                responseHeaders.setContentType(MediaType.APPLICATION_JSON);
                return new ResponseEntity<>(mapper.writeValueAsString(jsonResponseMap), responseHeaders, HttpStatus.OK);
            } else {
                return ResponseEntity.status(soapResponse.getStatusCode()).body(soapResponse.getBody());
            }

        } catch (Exception e) {
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .body("{\"error\":\"REST_TO_SOAP_ERROR\",\"message\":\"" + e.getMessage() + "\"}");
        }
    }

    private String buildSoapResponse(Map<?, ?> order) {
        return "<soapenv:Envelope xmlns:soapenv=\"http://schemas.xmlsoap.org/soap/envelope/\" xmlns:ord=\"http://mife.com/orders\">\n" +
                "  <soapenv:Header/>\n" +
                "  <soapenv:Body>\n" +
                "    <ord:GetOrderResponse>\n" +
                "      <ord:orderId>" + order.get("orderId") + "</ord:orderId>\n" +
                "      <ord:customerName>" + order.get("customerName") + "</ord:customerName>\n" +
                "      <ord:product>" + order.get("product") + "</ord:product>\n" +
                "      <ord:amount>" + order.get("amount") + "</ord:amount>\n" +
                "      <ord:status>" + order.get("status") + "</ord:status>\n" +
                "      <ord:createdAt>" + order.get("createdAt") + "</ord:createdAt>\n" +
                "    </ord:GetOrderResponse>\n" +
                "  </soapenv:Body>\n" +
                "</soapenv:Envelope>";
    }

    private String buildSoapRequestEnvelope(String orderId, String amount, String currency, String description) {
        return "<soapenv:Envelope xmlns:soapenv=\"http://schemas.xmlsoap.org/soap/envelope/\" xmlns:pay=\"http://mife.com/payments\">\n" +
                "  <soapenv:Header/>\n" +
                "  <soapenv:Body>\n" +
                "    <pay:ProcessPayment>\n" +
                "      <pay:orderId>" + orderId + "</pay:orderId>\n" +
                "      <pay:amount>" + amount + "</pay:amount>\n" +
                "      <pay:currency>" + currency + "</pay:currency>\n" +
                "      <pay:description>" + description + "</pay:description>\n" +
                "    </pay:ProcessPayment>\n" +
                "  </soapenv:Body>\n" +
                "</soapenv:Envelope>";
    }

    private String buildFaultEnvelope(String code, String message) {
        return "<soapenv:Envelope xmlns:soapenv=\"http://schemas.xmlsoap.org/soap/envelope/\">\n" +
                "  <soapenv:Body>\n" +
                "    <soapenv:Fault>\n" +
                "      <faultcode>" + code + "</faultcode>\n" +
                "      <faultstring>" + message + "</faultstring>\n" +
                "    </soapenv:Fault>\n" +
                "  </soapenv:Body>\n" +
                "</soapenv:Envelope>";
    }
}
