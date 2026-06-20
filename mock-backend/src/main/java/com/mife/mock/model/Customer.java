package com.mife.mock.model;

public class Customer {

    private String id;
    private String customerId;
    private String name;
    private String email;
    private String phone;
    private String tier;
    private String detailLevel;

    // Internal-only fields
    private String internalNotes;
    private String internalId;
    private double creditLimit;
    private String debugInfo;

    public Customer() {
    }

    public Customer(String id, String customerId, String name, String email,
                    String phone, String tier, String detailLevel,
                    String internalNotes, String internalId, double creditLimit,
                    String debugInfo) {
        this.id = id;
        this.customerId = customerId;
        this.name = name;
        this.email = email;
        this.phone = phone;
        this.tier = tier;
        this.detailLevel = detailLevel;
        this.internalNotes = internalNotes;
        this.internalId = internalId;
        this.creditLimit = creditLimit;
        this.debugInfo = debugInfo;
    }

    public String getId() {
        return id;
    }

    public void setId(String id) {
        this.id = id;
    }

    public String getCustomerId() {
        return customerId;
    }

    public void setCustomerId(String customerId) {
        this.customerId = customerId;
    }

    public String getName() {
        return name;
    }

    public void setName(String name) {
        this.name = name;
    }

    public String getEmail() {
        return email;
    }

    public void setEmail(String email) {
        this.email = email;
    }

    public String getPhone() {
        return phone;
    }

    public void setPhone(String phone) {
        this.phone = phone;
    }

    public String getTier() {
        return tier;
    }

    public void setTier(String tier) {
        this.tier = tier;
    }

    public String getDetailLevel() {
        return detailLevel;
    }

    public void setDetailLevel(String detailLevel) {
        this.detailLevel = detailLevel;
    }

    public String getInternalNotes() {
        return internalNotes;
    }

    public void setInternalNotes(String internalNotes) {
        this.internalNotes = internalNotes;
    }

    public String getInternalId() {
        return internalId;
    }

    public void setInternalId(String internalId) {
        this.internalId = internalId;
    }

    public double getCreditLimit() {
        return creditLimit;
    }

    public void setCreditLimit(double creditLimit) {
        this.creditLimit = creditLimit;
    }

    public String getDebugInfo() {
        return debugInfo;
    }

    public void setDebugInfo(String debugInfo) {
        this.debugInfo = debugInfo;
    }
}
