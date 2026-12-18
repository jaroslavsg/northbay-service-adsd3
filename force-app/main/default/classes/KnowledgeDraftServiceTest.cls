@IsTest
private class KnowledgeDraftServiceTest {
    private static Case createCase() {
        Case c = TestDataFactory.buildIncomingCase(
            'Email',
            'Anna Ozola',
            'anna@example.com'
        );
        c.Subject = 'Kettle stopped working';
        c.AI_Category__c = 'Product Issue';
        insert c;
        return [
            SELECT Id, CaseNumber, Subject, AI_Category__c
            FROM Case
            WHERE Id = :c.Id
        ];
    }

    private static KnowledgeDraftService.Request request(
        Id caseId,
        String notes
    ) {
        KnowledgeDraftService.Request r = new KnowledgeDraftService.Request();
        r.caseId = caseId;
        r.resolutionNotes = notes;
        return r;
    }

    private static Knowledge__kav reload(Id articleId) {
        return [
            SELECT
                Title,
                UrlName,
                Summary,
                Answer__c,
                Category__c,
                Source_Case__c,
                Is_AI_Generated__c,
                PublishStatus,
                RecordType.DeveloperName
            FROM Knowledge__kav
            WHERE Id = :articleId
        ];
    }

    @IsTest
    static void shouldCreateAiDraft() {
        Case c = createCase();
        AiGatewayStub stub = new AiGatewayStub(
            '{"title": "What if my kettle stops working?", "summary": "Offer a replacement under the 2-year guarantee.", "answer": "Ask for a photo.\\n\\nSend a replacement."}'
        );
        AiGateways.setGateway(stub);

        Test.startTest();
        List<KnowledgeDraftService.Result> results = KnowledgeDraftService.createDrafts(
            new List<KnowledgeDraftService.Request>{
                request(c.Id, 'Sent a replacement kettle.')
            }
        );
        Test.stopTest();

        Assert.isTrue(results[0].aiUsed, 'AI should have written the draft');
        Assert.isNull(results[0].message, 'No message when AI worked');
        Knowledge__kav draft = reload(results[0].draftArticleId);
        Assert.areEqual(
            'What if my kettle stops working?',
            draft.Title,
            'Title from AI'
        );
        Assert.areEqual(
            'Offer a replacement under the 2-year guarantee.',
            draft.Summary,
            'Summary from AI'
        );
        Assert.areEqual(
            '<p>Ask for a photo.</p><p>Send a replacement.</p>',
            draft.Answer__c,
            'Answer from AI as HTML paragraphs'
        );
        Assert.areEqual(
            'Product Issue',
            draft.Category__c,
            'Category from the case'
        );
        Assert.areEqual(c.Id, draft.Source_Case__c, 'Source case set');
        Assert.isTrue(draft.Is_AI_Generated__c, 'AI Generated checked');
        Assert.areEqual(
            'Draft',
            draft.PublishStatus,
            'The article must stay a draft'
        );
        Assert.areEqual(
            'FAQ',
            draft.RecordType.DeveloperName,
            'Drafts are FAQ articles'
        );
        Assert.areEqual(
            'what-if-my-kettle-stops-working-case-' + c.CaseNumber,
            draft.UrlName,
            'URL name from title and case number'
        );
        Assert.areEqual(
            'Knowledge_Article_Draft',
            stub.templates[0],
            'The Knowledge_Article_Draft template is used'
        );
        Assert.areEqual(
            'Sent a replacement kettle.',
            stub.inputs[0].get('ResolutionNotes'),
            'Resolution notes are passed to AI'
        );
    }

    @IsTest
    static void shouldUseResolutionNotes_WhenAiFails() {
        Case c = createCase();
        AiGateways.setGateway(AiGatewayStub.failing());

        List<KnowledgeDraftService.Result> results = KnowledgeDraftService.createDrafts(
            new List<KnowledgeDraftService.Request>{
                request(c.Id, 'Sent a replacement kettle.\nCustomer happy.')
            }
        );

        Assert.isFalse(results[0].aiUsed, 'AI was not used');
        Assert.areEqual(
            Label.Case_Close_AI_Unavailable,
            results[0].message,
            'The agent is told AI was not available'
        );
        Knowledge__kav draft = reload(results[0].draftArticleId);
        Assert.areEqual(
            'Kettle stopped working',
            draft.Title,
            'Title falls back to the case subject'
        );
        Assert.areEqual(
            '<p>Sent a replacement kettle.<br>Customer happy.</p>',
            draft.Answer__c,
            'Answer falls back to the resolution notes'
        );
        Assert.isFalse(
            draft.Is_AI_Generated__c,
            'AI Generated stays unchecked'
        );
        Assert.areEqual(
            'Draft',
            draft.PublishStatus,
            'The article must stay a draft'
        );
    }

    @IsTest
    static void shouldUseResolutionNotes_WhenAnswerIsNotJson() {
        Case c = createCase();
        AiGateways.setGateway(new AiGatewayStub('I cannot do that.'));

        List<KnowledgeDraftService.Result> results = KnowledgeDraftService.createDrafts(
            new List<KnowledgeDraftService.Request>{
                request(c.Id, 'Replaced it.')
            }
        );

        Assert.isFalse(
            results[0].aiUsed,
            'A non-JSON answer counts as AI not available'
        );
        Assert.isFalse(
            reload(results[0].draftArticleId).Is_AI_Generated__c,
            'Fallback draft is not marked as AI'
        );
    }

    @IsTest
    static void shouldUseResolutionNotes_WhenAiAnswerIsIncomplete() {
        Case c = createCase();
        AiGateways.setGateway(new AiGatewayStub('{"title": "Only a title"}'));

        List<KnowledgeDraftService.Result> results = KnowledgeDraftService.createDrafts(
            new List<KnowledgeDraftService.Request>{
                request(c.Id, 'Replaced it.')
            }
        );

        Knowledge__kav draft = reload(results[0].draftArticleId);
        Assert.areEqual(
            'Kettle stopped working',
            draft.Title,
            'An incomplete AI answer falls back to the case'
        );
        Assert.isFalse(
            draft.Is_AI_Generated__c,
            'Fallback draft is not marked as AI'
        );
    }

    @IsTest
    static void shouldCreateDraftsInBulkWithUniqueUrlNames() {
        // 50 drafts: the Developer Edition org limits the number of knowledge
        // articles; the service itself uses one query and one insert for any size.
        Integer bulkSize = 50;
        AiGateways.setGateway(
            new AiGatewayStub(
                '{"title": "Same question", "summary": "Short.", "answer": "Long answer."}'
            )
        );
        List<Case> cases = new List<Case>();
        for (Integer i = 0; i < bulkSize; i++) {
            cases.add(TestDataFactory.buildIncomingCase('Phone', null, null));
        }
        insert cases;
        List<KnowledgeDraftService.Request> requests = new List<KnowledgeDraftService.Request>();
        for (Case c : cases) {
            requests.add(request(c.Id, 'Answered the question.'));
        }

        Test.startTest();
        List<KnowledgeDraftService.Result> results = KnowledgeDraftService.createDrafts(
            requests
        );
        Test.stopTest();

        Assert.areEqual(bulkSize, results.size(), 'One result per request');
        Set<String> urlNames = new Set<String>();
        for (Knowledge__kav k : [
            SELECT UrlName
            FROM Knowledge__kav
            WHERE Source_Case__c IN :cases
        ]) {
            urlNames.add(k.UrlName);
        }
        Assert.areEqual(
            bulkSize,
            urlNames.size(),
            'Every draft gets a unique URL name'
        );
    }

    @IsTest
    static void shouldBuildSafeUrlName() {
        Assert.areEqual(
            'my-order-arrived-damaged-case-00001234',
            KnowledgeDraftService.urlName(
                '  My order arrived DAMAGED!! ',
                '00001234'
            ),
            'URL name uses lower-case words joined with hyphens'
        );
    }

    @IsTest
    static void shouldWorkForServiceAgentWithoutKnowledgeLicence() {
        Case c = createCase();
        AiGateways.setGateway(
            new AiGatewayStub(
                '{"title": "What if my kettle stops working?", "summary": "Replace it.", "answer": "Send a replacement."}'
            )
        );
        User agent = TestDataFactory.createUserWithPermissionSets(
            new List<String>{ 'Service_Agent' }
        );
        List<KnowledgeDraftService.Result> results;

        Test.startTest();
        System.runAs(agent) {
            results = KnowledgeDraftService.createDrafts(
                new List<KnowledgeDraftService.Request>{
                    request(c.Id, 'Sent a replacement.')
                }
            );
        }
        Test.stopTest();

        Assert.isNotNull(
            results[0].draftArticleId,
            'An agent can capture a draft article'
        );
        Assert.areEqual(
            'Draft',
            reload(results[0].draftArticleId).PublishStatus,
            'The article stays a draft'
        );
    }
}
