package com.mife.mock.model;

public class Order {

    private String id;
    private String orderId;
    private String customerName;
    private String product;
    private double amount;
    private String status;
    private String createdAt;

    // Internal-only fields (should be filtered by MI for external APIs)
    private String internalNotes;
    private double costPrice;
    private String supplierCode;
    private String internalId;
    private String debugInfo;
    private String auditTrail;

    public Order() {
    }

    public Order(String id, String orderId, String customerName, String product,
                 double amount, String status, String createdAt,
                 String internalNotes, double costPrice, String supplierCode,
                 String internalId, String debugInfo, String auditTrail) {
        this.id = id;
        this.orderId = orderId;
        this.customerName = customerName;
        this.product = product;
        this.amount = amount;
        this.status = status;
        this.createdAt = createdAt;
        this.internalNotes = internalNotes;
        this.costPrice = costPrice;
        this.supplierCode = supplierCode;
        this.internalId = internalId;
        this.debugInfo = debugInfo;
        this.auditTrail = auditTrail;
    }

    public String getId() {
        return id;
    }

    public void setId(String id) {
        this.id = id;
    }

    public String getOrderId() {
        return orderId;
    }

    public void setOrderId(String orderId) {
        this.orderId = orderId;
    }

    public String getCustomerName() {
        return customerName;
    }

    public void setCustomerName(String customerName) {
        this.customerName = customerName;
    }

    public String getProduct() {
        return product;
    }

    public void setProduct(String product) {
        this.product = product;
    }

    public double getAmount() {
        return amount;
    }

    public void setAmount(double amount) {
        this.amount = amount;
    }

    public String getStatus() {
        return status;
    }

    public void setStatus(String status) {
        this.status = status;
    }

    public String getCreatedAt() {
        return createdAt;
    }

    public void setCreatedAt(String createdAt) {
        this.createdAt = createdAt;
    }

    public String getInternalNotes() {
        return internalNotes;
    }

    public void setInternalNotes(String internalNotes) {
        this.internalNotes = internalNotes;
    }

    public double getCostPrice() {
        return costPrice;
    }

    public void setCostPrice(double costPrice) {
        this.costPrice = costPrice;
    }

    public String getSupplierCode() {
        return supplierCode;
    }

    public void setSupplierCode(String supplierCode) {
        this.supplierCode = supplierCode;
    }

    public String getInternalId() {
        return internalId;
    }

    public void setInternalId(String internalId) {
        this.internalId = internalId;
    }

    public String getDebugInfo() {
        return debugInfo;
    }

    public void setDebugInfo(String debugInfo) {
        this.debugInfo = debugInfo;
    }

    public String getAuditTrail() {
        return auditTrail;
    }

    public void setAuditTrail(String auditTrail) {
        this.auditTrail = auditTrail;
    }
}
