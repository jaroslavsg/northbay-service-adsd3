/**
 * Calls a generative AI prompt template. Implemented by PromptTemplateGateway
 * (Prompt Builder); tests use a stub because the AI service can't run in tests.
 */
public interface AiGateway {
    /**
     * Runs a prompt template and returns the generated text.
     * @param templateApiName developer name of the prompt template
     * @param inputs template inputs by input API name; Id values are passed as
     *        record inputs, all other values as text
     * @return the generated text
     * @throws AiGatewayException when the AI returns nothing or fails
     */
    String generate(String templateApiName, Map<String, Object> inputs);
}
