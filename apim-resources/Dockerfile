# ──────────────────────────────────────────────────────────
# WSO2 APIM Dockerfile – open-source community edition
# ──────────────────────────────────────────────────────────
FROM wso2/wso2am:4.3.0

# Copy custom deployment.toml (overrides default config)
COPY deployment.toml ${WSO2_SERVER_HOME}/repository/conf/deployment.toml

USER wso2carbon
