@IsTest
private class CaseAssistControllerTest {
    private static Case createCaseForVip(Boolean vip) {
        Account customer = TestDataFactory.buildPersonAccount(
            'Anna',
            'Ozola',
            'anna@example.com'
        );
        customer.VIP__pc = vip;
        customer.Customer_Number__c = 'C-1001';
        customer.Phone = '+371 20000000';
        insert customer;
        customer = [
            SELECT Id, PersonContactId
            FROM Account
            WHERE Id = :customer.Id
        ];
        Case c = TestDataFactory.buildIncomingCase('Phone', null, null);
        c.AccountId = customer.Id;
        c.ContactId = customer.PersonContactId;
        c.AI_Category__c = 'Billing and Payment';
        insert c;
        return c;
    }

    @IsTest
    static void shouldReturnCustomerSnapshot() {
        Case c = createCaseForVip(true);
        Case closedCase = TestDataFactory.buildIncomingCase(
            'Phone',
            null,
            null
        );
        closedCase.AccountId = c.AccountId;
        closedCase.Status = 'Closed';
        closedCase.Resolution_Code__c = 'Answered';
        insert closedCase;

        Test.startTest();
        CaseAssistController.CustomerSnapshot s = CaseAssistController.getCustomerSnapshot(
            c.Id
        );
        Test.stopTest();

        Assert.areEqual(c.AccountId, s.accountId, 'Account should be returned');
        Assert.areEqual('Anna Ozola', s.name, 'Name should be returned');
        Assert.areEqual(
            'C-1001',
            s.customerNumber,
            'Customer number should be returned'
        );
        Assert.areEqual(
            'anna@example.com',
            s.email,
            'Email should be returned'
        );
        Assert.areEqual('+371 20000000', s.phone, 'Phone should be returned');
        Assert.isTrue(s.isVip, 'VIP flag should be returned');
        Assert.areEqual(1, s.openCases, 'One open case');
        Assert.areEqual(2, s.totalCases, 'Two cases in total');
        Assert.isFalse(s.matchNeeded, 'No match needed');
    }

    @IsTest
    static void shouldReturnEmptySnapshot_WhenNoCustomer() {
        Case c = TestDataFactory.buildIncomingCase('Phone', null, null);
        c.Is_Customer_Match_Needed__c = true;
        insert c;

        CaseAssistController.CustomerSnapshot s = CaseAssistController.getCustomerSnapshot(
            c.Id
        );
        Assert.isNull(s.accountId, 'No account without a customer');
        Assert.isTrue(s.matchNeeded, 'Match needed flag should be returned');
        Assert.areEqual(0, s.totalCases, 'No case counts without a customer');
    }

    @IsTest
    static void shouldRejectInvalidCaseId() {
        Account a = TestDataFactory.buildPersonAccount(
            'A',
            'B',
            'a@example.com'
        );
        insert a;
        for (
            Id badId : new List<Id>{ null, a.Id, TestDataFactory.fakeCaseId(5) }
        ) {
            try {
                CaseAssistController.getCustomerSnapshot(badId);
                Assert.fail('An invalid case ID should be rejected: ' + badId);
            } catch (AuraHandledException e) {
                Assert.areEqual(
                    Label.Case_Assist_Error_Invalid_Case,
                    e.getMessage(),
                    'A clear message should be returned'
                );
            }
        }
    }

    @IsTest
    static void shouldRerunTriage() {
        AiGateways.setGateway(
            new AiGatewayStub(
                AiGatewayStub.triageAnswer(
                    'Complaint',
                    'Negative',
                    'High',
                    'Unhappy.'
                )
            )
        );
        Case c = createCaseForVip(false);

        Test.startTest();
        CaseAssistController.retriage(c.Id);
        Test.stopTest();

        c = [
            SELECT AI_Category__c, AI_Triage_Status__c
            FROM Case
            WHERE Id = :c.Id
        ];
        Assert.areEqual(
            'Complaint',
            c.AI_Category__c,
            'Re-run should save the new AI category'
        );
        Assert.areEqual(
            'Completed',
            c.AI_Triage_Status__c,
            'Re-run should complete triage'
        );
    }

    @IsTest
    static void shouldSuggestAndAttachArticles() {
        Case c = createCaseForVip(false);
        Knowledge__kav billing = TestDataFactory.createPublishedArticle(
            'Charged twice',
            'Billing and Payment'
        );
        Knowledge__kav order = TestDataFactory.createPublishedArticle(
            'Delivery times',
            'Order and Delivery'
        );
        Test.setFixedSearchResults(new List<Id>{ order.Id, billing.Id });

        Test.startTest();
        List<CaseAssistController.ArticleSuggestion> before = CaseAssistController.suggestArticles(
            c.Id,
            'Billing and Payment'
        );
        CaseAssistController.attachArticle(c.Id, billing.KnowledgeArticleId);
        CaseAssistController.attachArticle(c.Id, billing.KnowledgeArticleId);
        List<CaseAssistController.ArticleSuggestion> afterAttach = CaseAssistController.suggestArticles(
            c.Id,
            'Billing and Payment'
        );
        Test.stopTest();

        Assert.areEqual(2, before.size(), 'Both articles should be suggested');
        Assert.areEqual(
            billing.Id,
            before[0].id,
            'The same-category article comes first'
        );
        Assert.isTrue(
            before[0].sameCategory,
            'The first article is marked as same category'
        );
        Assert.isFalse(
            before[1].sameCategory,
            'The second article is another category'
        );
        Assert.isFalse(before[0].attached, 'Nothing is attached yet');
        Assert.isTrue(
            afterAttach[0].attached,
            'The attached article is marked'
        );
        Assert.areEqual(
            1,
            [SELECT COUNT() FROM CaseArticle WHERE CaseId = :c.Id],
            'Attaching twice creates one link'
        );
    }

    @IsTest
    static void shouldRejectInvalidArticleId() {
        Case c = createCaseForVip(false);
        try {
            CaseAssistController.attachArticle(c.Id, c.AccountId);
            Assert.fail('A non-article ID should be rejected');
        } catch (AuraHandledException e) {
            Assert.areEqual(
                Label.Case_Assist_Error_Invalid_Article,
                e.getMessage(),
                'A clear message should be returned'
            );
        }
    }

    @IsTest
    static void shouldGenerateAndSaveReplyDraft() {
        Case c = createCaseForVip(false);
        Knowledge__kav billing = TestDataFactory.createPublishedArticle(
            'Charged twice',
            'Billing and Payment'
        );
        Test.setFixedSearchResults(new List<Id>{ billing.Id });
        AiGatewayStub stub = new AiGatewayStub(
            'Hi Anna,\n\nWe refunded the <duplicate> charge.\nIt shows in 5 days.\n\nKind regards,\nNorthbay Customer Service'
        );
        AiGateways.setGateway(stub);

        Test.startTest();
        String html = CaseAssistController.generateReplyDraft(c.Id);
        Test.stopTest();

        Assert.areEqual(
            '<p>Hi Anna,</p><p>We refunded the &lt;duplicate&gt; charge.<br>It shows in 5 days.</p><p>Kind regards,<br>Northbay Customer Service</p>',
            html,
            'The draft should be converted to safe HTML paragraphs'
        );
        Assert.areEqual(
            html,
            [SELECT AI_Reply_Draft__c FROM Case WHERE Id = :c.Id]
            .AI_Reply_Draft__c,
            'The draft should be saved on the case'
        );
        Assert.areEqual(
            'Case_Reply_Draft',
            stub.templates[0],
            'The Case_Reply_Draft template should be used'
        );
        Assert.areEqual(
            'Anna',
            stub.inputs[0].get('CustomerName'),
            'The customer first name should be passed'
        );
        Assert.isTrue(
            ((String) stub.inputs[0].get('KnowledgeContext'))
                .contains('Answer for Charged twice'),
            'The article answer should be passed to the AI'
        );
    }

    @IsTest
    static void shouldReturnClearError_WhenAiFails() {
        Case c = createCaseForVip(false);
        AiGateways.setGateway(AiGatewayStub.failing());
        try {
            CaseAssistController.generateReplyDraft(c.Id);
            Assert.fail('An AI failure should be reported');
        } catch (AuraHandledException e) {
            Assert.areEqual(
                Label.Case_Assist_Error_AI_Unavailable,
                e.getMessage(),
                'A clear message should be returned'
            );
        }
        Assert.isNull(
            [SELECT AI_Reply_Draft__c FROM Case WHERE Id = :c.Id]
            .AI_Reply_Draft__c,
            'No draft is saved when AI fails'
        );
    }

    @IsTest
    static void shouldFindCustomerFirstName() {
        Assert.areEqual(
            'Liga',
            CaseAssistController.customerFirstName(
                new Case(SuppliedName = ' Liga  Kalnina ')
            ),
            'Falls back to the first word of the supplied name'
        );
        Assert.areEqual(
            '',
            CaseAssistController.customerFirstName(new Case()),
            'Empty when no name is known'
        );
        Assert.areEqual(
            'No matching knowledge articles were found.',
            CaseAssistController.knowledgeContext(new List<Knowledge__kav>()),
            'The AI is told when no article matches'
        );
    }

    @IsTest
    static void shouldWorkForServiceAgent() {
        Case c = createCaseForVip(true);
        Knowledge__kav billing = TestDataFactory.createPublishedArticle(
            'Charged twice',
            'Billing and Payment'
        );
        Test.setFixedSearchResults(new List<Id>{ billing.Id });
        AiGateways.setGateway(new AiGatewayStub('Hi Anna,\n\nThanks.'));
        User agent = TestDataFactory.createUserWithPermissionSets(
            new List<String>{ 'Service_Agent' }
        );
        // Case and Account sharing is public read/write in this org, so no share records are needed

        Test.startTest();
        System.runAs(agent) {
            CaseAssistController.CustomerSnapshot s = CaseAssistController.getCustomerSnapshot(
                c.Id
            );
            Assert.areEqual(
                'C-1001',
                s.customerNumber,
                'Agents can see the customer number'
            );
            Assert.isTrue(s.isVip, 'Agents can see the VIP flag');
            List<CaseAssistController.ArticleSuggestion> suggestions = CaseAssistController.suggestArticles(
                c.Id,
                null
            );
            Assert.areEqual(
                1,
                suggestions.size(),
                'Agents get article suggestions'
            );
            CaseAssistController.attachArticle(
                c.Id,
                billing.KnowledgeArticleId
            );
            String html = CaseAssistController.generateReplyDraft(c.Id);
            Assert.areEqual(
                '<p>Hi Anna,</p><p>Thanks.</p>',
                html,
                'Agents can generate a reply draft'
            );
        }
        Test.stopTest();
        Assert.areEqual(
            1,
            [SELECT COUNT() FROM CaseArticle WHERE CaseId = :c.Id],
            'Agents can attach articles'
        );
    }
}
