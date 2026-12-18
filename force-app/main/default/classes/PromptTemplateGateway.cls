/**
 * AiGateway implementation that runs Prompt Builder templates through the
 * Einstein generative AI service (Einstein Trust Layer).
 */
public with sharing class PromptTemplateGateway implements AiGateway {
    /**
     * Runs the prompt template and returns the first generation.
     * @param templateApiName developer name of the prompt template
     * @param inputs template inputs by input API name (Id = record input)
     * @return generated text
     * @throws AiGatewayException when the service fails or returns no text
     */
    public String generate(String templateApiName, Map<String, Object> inputs) {
        ConnectApi.EinsteinPromptTemplateGenerationsInput request = new ConnectApi.EinsteinPromptTemplateGenerationsInput();
        request.isPreview = false;
        request.inputParams = new Map<String, ConnectApi.WrappedValue>();
        for (String name : inputs.keySet()) {
            ConnectApi.WrappedValue wrapped = new ConnectApi.WrappedValue();
            Object value = inputs.get(name);
            wrapped.value = value instanceof Id
                ? (Object) new Map<String, String>{ 'id' => (String) value }
                : value;
            request.inputParams.put('Input:' + name, wrapped);
        }
        request.additionalConfig = new ConnectApi.EinsteinLlmAdditionalConfigInput();
        request.additionalConfig.applicationName = 'PromptBuilderPreview';

        ConnectApi.EinsteinPromptTemplateGenerationsRepresentation response;
        try {
            response = ConnectApi.EinsteinLLM.generateMessagesForPromptTemplate(
                templateApiName,
                request
            );
        } catch (Exception e) {
            throw new AiGatewayException('AI service error: ' + e.getMessage());
        }
        return extractText(response);
    }

    /**
     * Returns the first generated text of a response.
     * @param response the service response
     * @return generated text
     * @throws AiGatewayException when the response has no text
     */
    @TestVisible
    private static String extractText(
        ConnectApi.EinsteinPromptTemplateGenerationsRepresentation response
    ) {
        if (
            response == null ||
            response.generations == null ||
            response.generations.isEmpty() ||
            String.isBlank(response.generations[0].text)
        ) {
            throw new AiGatewayException('AI service returned no text.');
        }
        return response.generations[0].text;
    }
}
