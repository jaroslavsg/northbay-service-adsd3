@IsTest
private class CaseTriageServiceTest {
    private static Id queueId(String developerName) {
        return [
            SELECT Id
            FROM Group
            WHERE Type = 'Queue' AND DeveloperName = :developerName
        ]
        .Id;
    }

    private static User loader;

    /** Inserts cases as a user with the bypass permission, so the insert itself
     * starts no background triage and only the call under test runs. */
    private static void insertWithoutTriage(List<Case> cases) {
        if (loader == null) {
            loader = TestDataFactory.createUserWithPermissionSets(
                new List<String>{ 'Service_Agent' }
            );
            System.runAs(new User(Id = UserInfo.getUserId())) {
                TestDataFactory.grantBypassPermission(loader.Id);
            }
        }
        System.runAs(loader) {
            // Data-load style insert: supplied fields are written directly
            Database.insert(cases, AccessLevel.SYSTEM_MODE);
        }
    }

    private static Case insertCaseOwnedBy(Id ownerId, String priority) {
        Case c = TestDataFactory.buildIncomingCase('Phone', null, null);
        c.Priority = priority;
        c.OwnerId = ownerId;
        insertWithoutTriage(new List<Case>{ c });
        return c;
    }

    private static Case reload(Id caseId) {
        return [
            SELECT
                AI_Category__c,
                AI_Sentiment__c,
                AI_Summary__c,
                AI_Triage_Status__c,
                AI_Triaged_On__c,
                AI_Triage_Error__c,
                Priority,
                OwnerId,
                CreatedDate,
                First_Response_Due__c
            FROM Case
            WHERE Id = :caseId
        ];
    }

    @IsTest
    static void shouldFillAiFields_WhenAnswerIsValid() {
        Case c = insertCaseOwnedBy(queueId('General'), 'Medium');
        AiGatewayStub stub = new AiGatewayStub(
            AiGatewayStub.triageAnswer(
                'Order and Delivery',
                'Neutral',
                'Medium',
                'Customer asks where order NB1 is.'
            )
        );

        Test.startTest();
        new CaseTriageService(stub).triage(new List<Id>{ c.Id });
        Test.stopTest();

        Case saved = reload(c.Id);
        Assert.areEqual(
            'Order and Delivery',
            saved.AI_Category__c,
            'Category should come from AI'
        );
        Assert.areEqual(
            'Neutral',
            saved.AI_Sentiment__c,
            'Sentiment should come from AI'
        );
        Assert.areEqual(
            'Customer asks where order NB1 is.',
            saved.AI_Summary__c,
            'Summary should come from AI'
        );
        Assert.areEqual(
            'Medium',
            saved.Priority,
            'Priority should come from AI'
        );
        Assert.areEqual(
            CaseTriageService.STATUS_COMPLETED,
            saved.AI_Triage_Status__c,
            'Status should be Completed'
        );
        Assert.isNotNull(saved.AI_Triaged_On__c, 'Triaged On should be set');
        Assert.isNull(saved.AI_Triage_Error__c, 'Error should be blank');
        Assert.areEqual(
            queueId('General'),
            saved.OwnerId,
            'A neutral order question stays in General'
        );
        Assert.areEqual(
            'Case_Triage',
            stub.templates[0],
            'The Case_Triage template should be used'
        );
        Assert.areEqual(
            c.Id,
            stub.inputs[0].get('SupportCase'),
            'The case should be passed as the record input'
        );
    }

    @IsTest
    static void shouldUseDefaults_WhenAnswerHasUnknownValues() {
        Case c = insertCaseOwnedBy(queueId('General'), 'Low');
        AiGatewayStub stub = new AiGatewayStub(
            'Here you go: ```json\n' +
                AiGatewayStub.triageAnswer(
                    'Weather',
                    'Furious',
                    'Urgent',
                    'Text'
                ) +
                '\n```'
        );

        Test.startTest();
        new CaseTriageService(stub).triage(new List<Id>{ c.Id });
        Test.stopTest();

        Case saved = reload(c.Id);
        Assert.areEqual(
            'General Inquiry',
            saved.AI_Category__c,
            'Unknown category falls back to General Inquiry'
        );
        Assert.areEqual(
            'Neutral',
            saved.AI_Sentiment__c,
            'Unknown sentiment falls back to Neutral'
        );
        Assert.areEqual(
            'Medium',
            saved.Priority,
            'Unknown priority falls back to Medium'
        );
        Assert.areEqual(
            CaseTriageService.STATUS_COMPLETED,
            saved.AI_Triage_Status__c,
            'Triage should still complete'
        );
    }

    @IsTest
    static void shouldAcceptValuesInAnyCase() {
        Case c = insertCaseOwnedBy(queueId('General'), 'Medium');
        AiGatewayStub stub = new AiGatewayStub(
            AiGatewayStub.triageAnswer(
                'billing and payment',
                'NEGATIVE',
                'low',
                'Text'
            )
        );

        Test.startTest();
        new CaseTriageService(stub).triage(new List<Id>{ c.Id });
        Test.stopTest();

        Case saved = reload(c.Id);
        Assert.areEqual(
            'Billing and Payment',
            saved.AI_Category__c,
            'Category matching ignores letter case'
        );
        Assert.areEqual(
            'Negative',
            saved.AI_Sentiment__c,
            'Sentiment matching ignores letter case'
        );
        Assert.areEqual(
            'Low',
            saved.Priority,
            'Priority matching ignores letter case'
        );
    }

    @IsTest
    static void shouldKeepHighPriority_WhenCustomerIsVip() {
        Account vip = TestDataFactory.buildPersonAccount(
            'Vera',
            'Vip',
            'vera@example.com'
        );
        vip.VIP__pc = true;
        insert vip;
        Case c = TestDataFactory.buildIncomingCase('Phone', null, null);
        c.AccountId = vip.Id;
        insertWithoutTriage(new List<Case>{ c });
        Assert.areEqual(
            'High',
            reload(c.Id).Priority,
            'Phase 1 VIP flow should set High on create'
        );

        AiGatewayStub stub = new AiGatewayStub(
            AiGatewayStub.triageAnswer(
                'General Inquiry',
                'Positive',
                'Low',
                'Question.'
            )
        );
        Test.startTest();
        new CaseTriageService(stub).triage(new List<Id>{ c.Id });
        Test.stopTest();

        Assert.areEqual(
            'High',
            reload(c.Id).Priority,
            'A VIP case must stay High whatever AI suggests'
        );
    }

    @IsTest
    static void shouldRecalculateFirstResponseDue_WhenPriorityChanges() {
        Case c = insertCaseOwnedBy(queueId('General'), 'Medium');
        AiGatewayStub stub = new AiGatewayStub(
            AiGatewayStub.triageAnswer(
                'Billing and Payment',
                'Negative',
                'High',
                'Charged twice.'
            )
        );

        Test.startTest();
        new CaseTriageService(stub).triage(new List<Id>{ c.Id });
        Test.stopTest();

        Case saved = reload(c.Id);
        Assert.areEqual(
            'High',
            saved.Priority,
            'Priority should be raised to High'
        );
        Assert.areEqual(
            saved.CreatedDate.addHours(4),
            saved.First_Response_Due__c,
            'First Response Due should be created time + 4 hours'
        );
    }

    @IsTest
    static void shouldKeepFirstResponseDue_WhenPriorityUnchanged() {
        Case c = insertCaseOwnedBy(queueId('General'), 'Medium');
        Datetime before = reload(c.Id).First_Response_Due__c;
        AiGatewayStub stub = new AiGatewayStub(
            AiGatewayStub.triageAnswer(
                'Order and Delivery',
                'Neutral',
                'Medium',
                'Text'
            )
        );

        Test.startTest();
        new CaseTriageService(stub).triage(new List<Id>{ c.Id });
        Test.stopTest();

        Assert.areEqual(
            before,
            reload(c.Id).First_Response_Due__c,
            'First Response Due should not change'
        );
    }

    @IsTest
    static void shouldRouteToComplaints_WhenCategoryIsComplaint() {
        assertRouting('Complaint', 'Neutral', 'Medium', 'Complaints');
    }

    @IsTest
    static void shouldRouteToComplaints_WhenSentimentVeryNegative() {
        assertRouting(
            'Order and Delivery',
            'Very Negative',
            'Low',
            'Complaints'
        );
    }

    @IsTest
    static void shouldRouteToComplaints_WhenNegativeAndHigh() {
        assertRouting('Product Issue', 'Negative', 'High', 'Complaints');
    }

    @IsTest
    static void shouldStayInGeneral_WhenNegativeButNotHigh() {
        assertRouting('Product Issue', 'Negative', 'Medium', 'General');
    }

    private static void assertRouting(
        String category,
        String sentiment,
        String priority,
        String expectedQueue
    ) {
        Case c = insertCaseOwnedBy(queueId('General'), 'Medium');
        AiGatewayStub stub = new AiGatewayStub(
            AiGatewayStub.triageAnswer(category, sentiment, priority, 'Text')
        );

        Test.startTest();
        new CaseTriageService(stub).triage(new List<Id>{ c.Id });
        Test.stopTest();

        Assert.areEqual(
            queueId(expectedQueue),
            reload(c.Id).OwnerId,
            category +
                '/' +
                sentiment +
                '/' +
                priority +
                ' should be routed to ' +
                expectedQueue
        );
    }

    @IsTest
    static void shouldNotChangeOwner_WhenAgentOwnsCase() {
        Case c = insertCaseOwnedBy(UserInfo.getUserId(), 'Medium');
        AiGatewayStub stub = new AiGatewayStub(
            AiGatewayStub.triageAnswer(
                'Complaint',
                'Very Negative',
                'High',
                'Angry.'
            )
        );

        Test.startTest();
        new CaseTriageService(stub).triage(new List<Id>{ c.Id });
        Test.stopTest();

        Assert.areEqual(
            UserInfo.getUserId(),
            reload(c.Id).OwnerId,
            'A case owned by an agent keeps its owner'
        );
    }

    @IsTest
    static void shouldMarkFailed_WhenAiFails() {
        Case c = insertCaseOwnedBy(queueId('General'), 'Low');

        Test.startTest();
        new CaseTriageService(AiGatewayStub.failing())
            .triage(new List<Id>{ c.Id });
        Test.stopTest();

        Case saved = reload(c.Id);
        Assert.areEqual(
            CaseTriageService.STATUS_FAILED,
            saved.AI_Triage_Status__c,
            'Status should be Failed'
        );
        Assert.isTrue(
            saved.AI_Triage_Error__c.contains('AI service error'),
            'Error should explain the problem'
        );
        Assert.areEqual(
            'Low',
            saved.Priority,
            'Priority should stay as it was'
        );
        Assert.areEqual(
            queueId('General'),
            saved.OwnerId,
            'Case should stay in General'
        );
        Assert.isNull(saved.AI_Category__c, 'No category should be set');
    }

    @IsTest
    static void shouldMarkFailed_WhenAnswerIsNotJson() {
        Case c = insertCaseOwnedBy(queueId('General'), 'Medium');

        Test.startTest();
        new CaseTriageService(
                new AiGatewayStub('Sorry, I cannot help with that.')
            )
            .triage(new List<Id>{ c.Id });
        Test.stopTest();

        Case saved = reload(c.Id);
        Assert.areEqual(
            CaseTriageService.STATUS_FAILED,
            saved.AI_Triage_Status__c,
            'Non-JSON answer should fail'
        );
        Assert.areEqual(
            'AI answer is not JSON.',
            saved.AI_Triage_Error__c,
            'Error should say the answer is not JSON'
        );
    }

    @IsTest
    static void shouldMarkFailed_WhenJsonIsBroken() {
        Case c = insertCaseOwnedBy(queueId('General'), 'Medium');

        Test.startTest();
        new CaseTriageService(new AiGatewayStub('{"category": "Complaint", }}'))
            .triage(new List<Id>{ c.Id });
        Test.stopTest();

        Assert.areEqual(
            'AI answer is not valid JSON.',
            reload(c.Id).AI_Triage_Error__c,
            'Broken JSON should fail'
        );
    }

    @IsTest
    static void shouldMarkFailed_WhenAnswerIsEmpty() {
        Case c = insertCaseOwnedBy(queueId('General'), 'Medium');

        Test.startTest();
        new CaseTriageService(new AiGatewayStub(''))
            .triage(new List<Id>{ c.Id });
        Test.stopTest();

        Assert.areEqual(
            'AI returned an empty answer.',
            reload(c.Id).AI_Triage_Error__c,
            'Empty answer should fail'
        );
    }

    @IsTest
    static void shouldTriageAllCases_WhenRunInBulk() {
        Id generalQueueId = queueId('General');
        List<Case> cases = new List<Case>();
        for (Integer i = 0; i < 200; i++) {
            Case c = TestDataFactory.buildIncomingCase('Phone', null, null);
            c.OwnerId = generalQueueId;
            cases.add(c);
        }
        insertWithoutTriage(cases);
        List<Id> ids = new List<Id>(new Map<Id, Case>(cases).keySet());
        AiGatewayStub stub = new AiGatewayStub(
            AiGatewayStub.triageAnswer('Complaint', 'Negative', 'High', 'Text')
        );

        Test.startTest();
        new CaseTriageService(stub).triage(ids);
        Test.stopTest();

        Assert.areEqual(
            200,
            [
                SELECT COUNT()
                FROM Case
                WHERE
                    AI_Triage_Status__c = 'Completed'
                    AND OwnerId = :queueId('Complaints')
            ],
            'All 200 cases should be triaged and routed'
        );
    }

    @IsTest
    static void shouldStartOneJobPerTenCases() {
        List<Id> ids = new List<Id>();
        for (Integer i = 0; i < 95; i++) {
            ids.add(TestDataFactory.fakeCaseId(i));
        }
        Test.startTest();
        CaseTriageService.enqueue(ids);
        Integer jobs = Limits.getQueueableJobs();
        CaseTriageService.enqueue(new List<Id>());
        Integer jobsAfterEmpty = Limits.getQueueableJobs();
        Test.stopTest();

        Assert.areEqual(
            10,
            jobs,
            '95 cases should start 10 jobs of up to 10 cases'
        );
        Assert.areEqual(
            jobs,
            jobsAfterEmpty,
            'No job should start for an empty list'
        );
    }

    @IsTest
    static void shouldCapJobsPerTransaction() {
        List<Id> ids = new List<Id>();
        for (Integer i = 0; i < 450; i++) {
            ids.add(TestDataFactory.fakeCaseId(i));
        }
        Test.startTest();
        CaseTriageService.enqueue(ids);
        Integer jobs = Limits.getQueueableJobs();
        Test.stopTest();

        Assert.areEqual(
            CaseTriageService.MAX_JOBS_PER_TRANSACTION,
            jobs,
            'At most 40 jobs start; the rest is chained'
        );
    }

    @IsTest
    static void shouldAllowAgentToReadButNotEditTriageStatus() {
        User agent = TestDataFactory.createUserWithPermissionSets(
            new List<String>{ 'Service_Agent' }
        );
        System.runAs(agent) {
            Assert.isTrue(
                Schema.SObjectType.Case.fields.AI_Category__c.isUpdateable(),
                'Agents can correct AI Category'
            );
            Assert.isTrue(
                Schema.SObjectType.Case.fields.AI_Sentiment__c.isUpdateable(),
                'Agents can correct AI Sentiment'
            );
            Assert.isTrue(
                Schema.SObjectType.Case.fields.AI_Summary__c.isAccessible(),
                'Agents can read AI Summary'
            );
            Assert.isTrue(
                Schema.SObjectType.Case.fields.AI_Triage_Status__c.isAccessible(),
                'Agents can read AI Triage Status'
            );
            Assert.isFalse(
                Schema.SObjectType.Case.fields.AI_Triage_Status__c.isUpdateable(),
                'Agents cannot edit AI Triage Status'
            );
            Assert.isFalse(
                Schema.SObjectType.Case.fields.AI_Triaged_On__c.isUpdateable(),
                'Agents cannot edit AI Triaged On'
            );
            Assert.isFalse(
                Schema.SObjectType.Case.fields.AI_Triage_Error__c.isUpdateable(),
                'Agents cannot edit AI Triage Error'
            );
        }
    }

    @IsTest
    static void shouldMarkFailed_WhenResultCannotBeSaved() {
        Case c = insertCaseOwnedBy(queueId('General'), 'Medium');
        Case invalidResult = new Case(
            Id = c.Id,
            AI_Category__c = 'Not a category',
            AI_Triage_Status__c = CaseTriageService.STATUS_COMPLETED
        );

        Test.startTest();
        CaseTriageService.saveResults(new List<Case>{ invalidResult });
        Test.stopTest();

        Case saved = reload(c.Id);
        Assert.areEqual(
            CaseTriageService.STATUS_FAILED,
            saved.AI_Triage_Status__c,
            'A result that cannot be saved should mark the case as Failed'
        );
        Assert.isTrue(
            saved.AI_Triage_Error__c.startsWith('Could not save the AI result'),
            'The save error should be shown on the case'
        );
    }
}
