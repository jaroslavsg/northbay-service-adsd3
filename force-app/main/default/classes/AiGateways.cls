/**
 * Gives services the AiGateway to use. Production code gets the Prompt Builder
 * gateway; tests replace it with a stub through setGateway.
 */
public with sharing class AiGateways {
    private static AiGateway current;

    /**
     * @return the gateway to use for AI calls
     */
    public static AiGateway get() {
        if (current == null) {
            current = new PromptTemplateGateway();
        }
        return current;
    }

    /**
     * Replaces the gateway (tests only).
     * @param gateway the stub to use
     */
    @TestVisible
    private static void setGateway(AiGateway gateway) {
        current = gateway;
    }
}
