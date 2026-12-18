@IsTest
private class CaseTriageQueueableTest {
    @IsTest
    static void shouldMarkPendingAndTriage_WhenCaseIsCreated() {
        AiGateways.setGateway(
            new AiGatewayStub(
                AiGatewayStub.triageAnswer(
                    'Returns and Refunds',
                    'Neutral',
                    'Low',
                    'Wants to return a lamp.'
                )
            )
        );
        Case c = TestDataFactory.buildIncomingCase(
            'Email',
            'Anna Ozola',
            'anna@example.com'
        );

        Test.startTest();
        insert c;
        Assert.areEqual(
            CaseTriageService.STATUS_PENDING,
            [SELECT AI_Triage_Status__c FROM Case WHERE Id = :c.Id]
            .AI_Triage_Status__c,
            'A new case should be Pending until the background job runs'
        );
        Test.stopTest();

        c = [
            SELECT AI_Triage_Status__c, AI_Category__c, Priority
            FROM Case
            WHERE Id = :c.Id
        ];
        Assert.areEqual(
            CaseTriageService.STATUS_COMPLETED,
            c.AI_Triage_Status__c,
            'The background job should complete triage'
        );
        Assert.areEqual(
            'Returns and Refunds',
            c.AI_Category__c,
            'The AI category should be saved'
        );
        Assert.areEqual('Low', c.Priority, 'The AI priority should be saved');
    }

    @IsTest
    static void shouldTriageBulkInsert() {
        AiGateways.setGateway(
            new AiGatewayStub(
                AiGatewayStub.triageAnswer(
                    'General Inquiry',
                    'Positive',
                    'Low',
                    'Thanks.'
                )
            )
        );
        List<Case> cases = new List<Case>();
        for (Integer i = 0; i < 200; i++) {
            cases.add(
                TestDataFactory.buildIncomingCase(
                    'Web',
                    'Customer ' + i,
                    'customer' + i + '@example.com'
                )
            );
        }

        Test.startTest();
        insert cases;
        Test.stopTest();

        Assert.areEqual(
            200,
            [SELECT COUNT() FROM Case WHERE AI_Triage_Status__c = 'Completed'],
            'All 200 cases should be triaged by the background jobs'
        );
    }

    @IsTest
    static void shouldNotTriage_WhenUserHasBypassPermission() {
        AiGatewayStub stub = new AiGatewayStub(
            AiGatewayStub.triageAnswer(
                'General Inquiry',
                'Positive',
                'Low',
                'Thanks.'
            )
        );
        AiGateways.setGateway(stub);
        User loader = TestDataFactory.createUserWithPermissionSets(
            new List<String>{ 'Service_Agent' }
        );
        System.runAs(new User(Id = UserInfo.getUserId())) {
            TestDataFactory.grantBypassPermission(loader.Id);
        }
        Case c = TestDataFactory.buildIncomingCase('Phone', null, null);

        Test.startTest();
        System.runAs(loader) {
            Database.insert(c, AccessLevel.SYSTEM_MODE);
        }
        Test.stopTest();

        Assert.isNull(
            [SELECT AI_Triage_Status__c FROM Case WHERE Id = :c.Id]
            .AI_Triage_Status__c,
            'Bypassed cases are not marked Pending'
        );
        Assert.areEqual(
            0,
            stub.templates.size(),
            'No AI call should be made for bypassed cases'
        );
    }

    @IsTest
    static void shouldNotChainJobsInTests() {
        AiGatewayStub stub = new AiGatewayStub(
            AiGatewayStub.triageAnswer(
                'General Inquiry',
                'Positive',
                'Low',
                'Thanks.'
            )
        );
        AiGateways.setGateway(stub);
        Id unknownCase = TestDataFactory.fakeCaseId(1);
        Id carriedCase = TestDataFactory.fakeCaseId(2);

        Test.startTest();
        System.enqueueJob(
            new CaseTriageQueueable(
                new List<Id>{ unknownCase },
                new List<Id>{ carriedCase }
            )
        );
        Test.stopTest();

        Assert.areEqual(
            0,
            stub.templates.size(),
            'Cases that no longer exist are skipped and no chained job runs in tests'
        );
    }

    @IsTest
    static void shouldBuildNextJobFromCarryOver() {
        List<Id> carried = new List<Id>();
        for (Integer i = 0; i < 15; i++) {
            carried.add(TestDataFactory.fakeCaseId(i));
        }
        CaseTriageQueueable job = new CaseTriageQueueable(
            new List<Id>{ TestDataFactory.fakeCaseId(99) },
            carried
        );

        CaseTriageQueueable next = job.nextJob();
        Assert.areEqual(
            10,
            next.caseIds.size(),
            'The next job takes 10 carried-over cases'
        );
        Assert.areEqual(
            5,
            next.carryOver.size(),
            'The remaining 5 cases are carried over again'
        );
        Assert.isNull(
            next.nextJob().nextJob(),
            'No job is built when nothing is left'
        );
        Assert.areEqual(
            15,
            job.carryOver.size(),
            'Building the next job does not change the current job'
        );
    }
}
