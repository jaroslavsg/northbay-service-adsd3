/**
 * Test stub for AiGateway: returns a fixed answer, or throws, and records the
 * calls it received.
 */
@IsTest
public class AiGatewayStub implements AiGateway {
    public String answer;
    public Boolean fail = false;
    public List<String> templates = new List<String>();
    public List<Map<String, Object>> inputs = new List<Map<String, Object>>();

    /**
     * @param answer text to return from every call
     */
    public AiGatewayStub(String answer) {
        this.answer = answer;
    }

    /**
     * @return a stub that throws AiGatewayException on every call
     */
    public static AiGatewayStub failing() {
        AiGatewayStub stub = new AiGatewayStub(null);
        stub.fail = true;
        return stub;
    }

    /**
     * Builds a triage answer in the JSON format the Case_Triage template returns.
     */
    public static String triageAnswer(
        String category,
        String sentiment,
        String priority,
        String summary
    ) {
        return JSON.serialize(
            new Map<String, String>{
                'category' => category,
                'sentiment' => sentiment,
                'priority' => priority,
                'summary' => summary
            }
        );
    }

    public String generate(
        String templateApiName,
        Map<String, Object> templateInputs
    ) {
        templates.add(templateApiName);
        inputs.add(templateInputs);
        if (fail) {
            throw new AiGatewayException('AI service error: test failure');
        }
        return answer;
    }
}
