package com.mife.mock.controller;

import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import javax.xml.parsers.DocumentBuilder;
import javax.xml.parsers.DocumentBuilderFactory;
import org.w3c.dom.Document;
import org.w3c.dom.NodeList;
import org.xml.sax.InputSource;

import java.io.StringReader;
import java.util.Map;
import java.util.UUID;

@RestController
@RequestMapping("/sb/soap/payments")
public class MockSoapPaymentController {

    @PostMapping(
            consumes = {MediaType.TEXT_XML_VALUE, MediaType.APPLICATION_XML_VALUE},
            produces = MediaType.TEXT_XML_VALUE)
    public ResponseEntity<?> processPayment(
            @RequestHeader(value = "X-SB-Auth-Token", required = false) String authToken,
            @RequestBody String soapXml,
            @RequestHeader Map<String, String> headers) {

        System.out.println("=== POST /sb/soap/payments - Headers ===");
        headers.forEach((key, value) -> System.out.println("  " + key + ": " + value));
        System.out.println("========================================");
        System.out.println("SOAP Request Body:");
        System.out.println(soapXml);
        System.out.println("========================================");

        if (authToken == null || authToken.isBlank()) {
            String errorResponse = """
                    <soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/">
                      <soapenv:Body>
                        <soapenv:Fault>
                          <faultcode>soapenv:Client</faultcode>
                          <faultstring>Missing X-SB-Auth-Token header</faultstring>
                        </soapenv:Fault>
                      </soapenv:Body>
                    </soapenv:Envelope>""";
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                    .contentType(MediaType.TEXT_XML)
                    .body(errorResponse);
        }

        // Parse SOAP XML to extract payment details
        String orderId = "UNKNOWN";
        String amount = "0.00";
        String currency = "USD";
        String description = "";

        try {
            DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
            factory.setNamespaceAware(true);
            // Disable external entities to prevent XXE attacks
            factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
            factory.setFeature("http://xml.org/sax/features/external-general-entities", false);
            factory.setFeature("http://xml.org/sax/features/external-parameter-entities", false);
            DocumentBuilder builder = factory.newDocumentBuilder();
            Document doc = builder.parse(new InputSource(new StringReader(soapXml)));

            orderId = extractElement(doc, "orderId", orderId);
            amount = extractElement(doc, "amount", amount);
            currency = extractElement(doc, "currency", currency);
            description = extractElement(doc, "description", description);

        } catch (Exception e) {
            System.err.println("Error parsing SOAP XML: " + e.getMessage());
            // Continue with defaults if parsing fails
        }

        String transactionId = "TXN-" + UUID.randomUUID().toString();
        String message = String.format("Payment processed for order %s, amount %s %s", orderId, amount, currency);

        System.out.println("Payment processed: txnId=" + transactionId + ", orderId=" + orderId +
                ", amount=" + amount + " " + currency);

        String soapResponse = String.format("""
                <soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:pay="http://mife.com/payments">
                  <soapenv:Body>
                    <pay:ProcessPaymentResponse>
                      <pay:transactionId>%s</pay:transactionId>
                      <pay:status>SUCCESS</pay:status>
                      <pay:message>%s</pay:message>
                    </pay:ProcessPaymentResponse>
                  </soapenv:Body>
                </soapenv:Envelope>""", transactionId, message);

        return ResponseEntity.ok()
                .contentType(MediaType.TEXT_XML)
                .body(soapResponse);
    }

    private String extractElement(Document doc, String localName, String defaultValue) {
        // Try namespace-aware first
        NodeList nodes = doc.getElementsByTagNameNS("http://mife.com/payments", localName);
        if (nodes.getLength() == 0) {
            // Fall back to local name search (handles cases without namespace prefix)
            nodes = doc.getElementsByTagName(localName);
        }
        if (nodes.getLength() == 0) {
            // Try with namespace prefix
            nodes = doc.getElementsByTagName("pay:" + localName);
        }
        if (nodes.getLength() > 0 && nodes.item(0).getTextContent() != null) {
            return nodes.item(0).getTextContent().trim();
        }
        return defaultValue;
    }
}
