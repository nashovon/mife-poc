FROM wso2/wso2mi:4.3.0

# Copy custom mediator JAR
COPY mediator-lib/target/mediator-lib-1.0.0.jar ${WSO2_SERVER_HOME}/lib/

# Copy synapse configs
COPY mi-resources/synapse-configs/ ${WSO2_SERVER_HOME}/repository/deployment/server/synapse-configs/default/

# Copy deployment.toml
COPY mi-resources/deployment.toml ${WSO2_SERVER_HOME}/conf/deployment.toml

USER wso2carbon
