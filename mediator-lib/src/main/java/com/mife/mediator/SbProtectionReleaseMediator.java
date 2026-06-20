package com.mife.mediator;

import org.apache.synapse.MessageContext;
import org.apache.synapse.mediators.AbstractMediator;

import java.util.concurrent.Semaphore;

/**
 * SbProtectionReleaseMediator releases the semaphore that was acquired by
 * {@link SbProtectionMediator}. This mediator must be placed in the outSequence
 * (or faultSequence) to ensure permits are always released.
 *
 * <p>Configurable property: {@code apiName} – must match the apiName used in
 * the corresponding SbProtectionMediator.</p>
 */
public class SbProtectionReleaseMediator extends AbstractMediator {

    private String apiName;

    /** No-arg constructor required by Synapse. */
    public SbProtectionReleaseMediator() {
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
            log.debug("SbProtectionReleaseMediator: Checking if permit needs release for apiName=" + apiName);
        }

        try {
            String permitAcquired = (String) synCtx.getProperty("SB_PERMIT_ACQUIRED");

            if (!"true".equals(permitAcquired)) {
                if (log.isDebugEnabled()) {
                    log.debug("SbProtectionReleaseMediator: No permit was acquired for apiName="
                            + apiName + ", skipping release.");
                }
                return true;
            }

            if (apiName == null || apiName.isEmpty()) {
                log.warn("SbProtectionReleaseMediator: apiName is not configured, cannot release permit");
                return true;
            }

            Semaphore semaphore = SbProtectionMediator.getSemaphoreMap().get(apiName);
            if (semaphore != null) {
                semaphore.release();
                // Clear the property to prevent double-release
                synCtx.setProperty("SB_PERMIT_ACQUIRED", "false");

                if (log.isDebugEnabled()) {
                    log.debug("SbProtectionReleaseMediator: Permit released for apiName=" + apiName
                            + ". Available permits=" + semaphore.availablePermits());
                }
            } else {
                log.warn("SbProtectionReleaseMediator: No semaphore found for apiName=" + apiName);
            }

        } catch (Exception e) {
            log.error("SbProtectionReleaseMediator: Error releasing permit for apiName=" + apiName, e);
        }

        return true;
    }
}
