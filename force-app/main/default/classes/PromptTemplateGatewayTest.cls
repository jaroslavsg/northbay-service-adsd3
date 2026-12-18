@IsTest
private class PromptTemplateGatewayTest {
    @IsTest
    static void shouldWrapServiceErrors() {
        // The Einstein service isn't available in Apex tests, so the call fails
        // and the gateway must turn that into an AiGatewayException.
        Case c = TestDataFactory.buildIncomingCase('Phone', null, null);
        insert c;
        AiGatewayException caught;
        Test.startTest();
        try {
            new PromptTemplateGateway()
                .generate(
                    'Case_Triage',
                    new Map<String, Object>{ 'SupportCase' => c.Id, 'Notes' => 'text' }
                );
        } catch (AiGatewayException e) {
            caught = e;
        }
        Test.stopTest();
        Assert.isNotNull(
            caught,
            'Service errors should be wrapped in AiGatewayException'
        );
        Assert.isTrue(
            caught.getMessage().startsWith('AI service'),
            'The message should say the AI service failed'
        );
    }

    @IsTest
    static void shouldReturnPromptBuilderGatewayByDefault() {
        Assert.isTrue(
            AiGateways.get() instanceof PromptTemplateGateway,
            'Production code should use Prompt Builder'
        );
    }

    @IsTest
    static void shouldReturnFirstGeneration() {
        ConnectApi.EinsteinPromptTemplateGenerationsRepresentation response = new ConnectApi.EinsteinPromptTemplateGenerationsRepresentation();
        ConnectApi.EinsteinLLMGenerationItemOutput item = new ConnectApi.EinsteinLLMGenerationItemOutput();
        item.text = '{"category": "Complaint"}';
        response.generations = new List<ConnectApi.EinsteinLLMGenerationItemOutput>{
            item
        };

        Assert.areEqual(
            '{"category": "Complaint"}',
            PromptTemplateGateway.extractText(response),
            'The first generation text should be returned'
        );
    }

    @IsTest
    static void shouldFail_WhenResponseHasNoText() {
        ConnectApi.EinsteinPromptTemplateGenerationsRepresentation empty = new ConnectApi.EinsteinPromptTemplateGenerationsRepresentation();
        empty.generations = new List<ConnectApi.EinsteinLLMGenerationItemOutput>();
        for (
            ConnectApi.EinsteinPromptTemplateGenerationsRepresentation response : new List<ConnectApi.EinsteinPromptTemplateGenerationsRepresentation>{
                null,
                empty
            }
        ) {
            try {
                PromptTemplateGateway.extractText(response);
                Assert.fail('An empty response should throw');
            } catch (AiGatewayException e) {
                Assert.areEqual(
                    'AI service returned no text.',
                    e.getMessage(),
                    'The message should say no text came back'
                );
            }
        }
    }
}
