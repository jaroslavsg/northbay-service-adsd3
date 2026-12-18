@IsTest
private class CaseCustomerMatchServiceTest {
    private static final Integer BULK_SIZE = 250;

    @IsTest
    static void shouldLinkCase_WhenOnePersonAccountHasEmail() {
        Account anna = TestDataFactory.buildPersonAccount(
            'Anna',
            'Ozola',
            'anna@example.com'
        );
        insert anna;
        anna = [SELECT Id, PersonContactId FROM Account WHERE Id = :anna.Id];

        Case c = TestDataFactory.buildIncomingCase(
            'Email',
            'Anna Ozola',
            'Anna@Example.com'
        );
        Test.startTest();
        insert c;
        Test.stopTest();

        c = [
            SELECT AccountId, ContactId, Is_Customer_Match_Needed__c
            FROM Case
            WHERE Id = :c.Id
        ];
        Assert.areEqual(
            anna.Id,
            c.AccountId,
            'Case should be linked to the matching Person Account'
        );
        Assert.areEqual(
            anna.PersonContactId,
            c.ContactId,
            'Case contact should be the Person Contact'
        );
        Assert.isFalse(
            c.Is_Customer_Match_Needed__c,
            'A single match should not be flagged'
        );
        Assert.areEqual(
            1,
            [SELECT COUNT() FROM Account WHERE IsPersonAccount = TRUE],
            'No new Person Account should be created for a known customer'
        );
    }

    @IsTest
    static void shouldLinkWebCase_WhenOnePersonAccountHasEmail() {
        Account anna = TestDataFactory.buildPersonAccount(
            'Anna',
            'Ozola',
            'anna@example.com'
        );
        insert anna;

        Case c = TestDataFactory.buildIncomingCase(
            'Web',
            'Anna Ozola',
            'anna@example.com'
        );
        Test.startTest();
        insert c;
        Test.stopTest();

        c = [SELECT AccountId, Origin FROM Case WHERE Id = :c.Id];
        Assert.areEqual('Web', c.Origin, 'Origin should stay Web');
        Assert.areEqual(
            anna.Id,
            c.AccountId,
            'Web case should be linked to the matching Person Account'
        );
    }

    @IsTest
    static void shouldCreatePersonAccount_WhenEmailIsUnknown() {
        Case c = TestDataFactory.buildIncomingCase(
            'Email',
            'Liga Maria Kalnina',
            'liga@example.com'
        );
        c.SuppliedPhone = '+371 20000000';

        Test.startTest();
        insert c;
        Test.stopTest();

        c = [SELECT AccountId, ContactId FROM Case WHERE Id = :c.Id];
        Assert.isNotNull(
            c.AccountId,
            'Case should be linked to a new Person Account'
        );
        Account created = [
            SELECT
                FirstName,
                LastName,
                PersonEmail,
                Phone,
                IsPersonAccount,
                PersonContactId
            FROM Account
            WHERE Id = :c.AccountId
        ];
        Assert.isTrue(
            created.IsPersonAccount,
            'New customer should be a Person Account'
        );
        Assert.areEqual(
            'Liga Maria',
            created.FirstName,
            'First name should be all words but the last'
        );
        Assert.areEqual(
            'Kalnina',
            created.LastName,
            'Last name should be the last word'
        );
        Assert.areEqual(
            'liga@example.com',
            created.PersonEmail,
            'Email should be copied'
        );
        Assert.areEqual(
            '+371 20000000',
            created.Phone,
            'Phone should be copied'
        );
        Assert.areEqual(
            created.PersonContactId,
            c.ContactId,
            'Case contact should be the new Person Contact'
        );
    }

    @IsTest
    static void shouldUseEmailAsLastName_WhenNameIsMissing() {
        Case c = TestDataFactory.buildIncomingCase(
            'Web',
            null,
            'j.smith@example.com'
        );

        Test.startTest();
        insert c;
        Test.stopTest();

        Account created = [
            SELECT FirstName, LastName
            FROM Account
            WHERE Id IN (SELECT AccountId FROM Case WHERE Id = :c.Id)
        ];
        Assert.isNull(
            created.FirstName,
            'First name should stay blank without a name'
        );
        Assert.areEqual(
            'j.smith',
            created.LastName,
            'Last name should be the part of the email before the @'
        );
    }

    @IsTest
    static void shouldUseSingleWordAsLastName() {
        Account a = CaseCustomerMatchService.buildPersonAccount(
            new Case(SuppliedName = '  Madonna  '),
            'm@example.com',
            null
        );
        Assert.isNull(a.FirstName, 'A single word name has no first name');
        Assert.areEqual(
            'Madonna',
            a.LastName,
            'A single word name is the last name'
        );
    }

    @IsTest
    static void shouldFlagCase_WhenSeveralPersonAccountsShareEmail() {
        insert new List<Account>{
            TestDataFactory.buildPersonAccount(
                'Tom',
                'Kemp',
                'kemp.family@example.com'
            ),
            TestDataFactory.buildPersonAccount(
                'Sara',
                'Kemp',
                'kemp.family@example.com'
            )
        };

        Case c = TestDataFactory.buildIncomingCase(
            'Email',
            'Kemp',
            'kemp.family@example.com'
        );
        Test.startTest();
        insert c;
        Test.stopTest();

        c = [
            SELECT AccountId, ContactId, Is_Customer_Match_Needed__c
            FROM Case
            WHERE Id = :c.Id
        ];
        Assert.isNull(
            c.AccountId,
            'An ambiguous case should not be linked to an account'
        );
        Assert.isNull(
            c.ContactId,
            'An ambiguous case should not be linked to a contact'
        );
        Assert.isTrue(
            c.Is_Customer_Match_Needed__c,
            'An ambiguous case should be flagged'
        );
        Assert.areEqual(
            2,
            [SELECT COUNT() FROM Account WHERE IsPersonAccount = TRUE],
            'No Person Account should be created for an ambiguous email'
        );
    }

    @IsTest
    static void shouldNotChangeCase_WhenContactAlreadySet() {
        Account known = TestDataFactory.buildPersonAccount(
            'Anna',
            'Ozola',
            'anna@example.com'
        );
        Account other = TestDataFactory.buildPersonAccount(
            'Peter',
            'Liepa',
            'peter@example.com'
        );
        insert new List<Account>{ known, other };
        other = [SELECT Id, PersonContactId FROM Account WHERE Id = :other.Id];

        Case c = TestDataFactory.buildIncomingCase(
            'Email',
            'Anna Ozola',
            'anna@example.com'
        );
        c.ContactId = other.PersonContactId;
        Test.startTest();
        insert c;
        Test.stopTest();

        c = [SELECT ContactId FROM Case WHERE Id = :c.Id];
        Assert.areEqual(
            other.PersonContactId,
            c.ContactId,
            'An existing contact must not be replaced'
        );
        Assert.areEqual(
            2,
            [SELECT COUNT() FROM Account],
            'No Person Account should be created'
        );
    }

    @IsTest
    static void shouldIgnoreCase_WhenOriginIsPhone() {
        Case c = TestDataFactory.buildIncomingCase(
            'Phone',
            'Anna Ozola',
            'anna@example.com'
        );
        Test.startTest();
        insert c;
        Test.stopTest();

        c = [SELECT AccountId FROM Case WHERE Id = :c.Id];
        Assert.isNull(c.AccountId, 'Phone cases are not matched');
        Assert.areEqual(
            0,
            [SELECT COUNT() FROM Account],
            'No Person Account should be created for phone cases'
        );
    }

    @IsTest
    static void shouldSkipMatching_WhenUserHasBypassPermission() {
        User loader = TestDataFactory.createUserWithPermissionSets(
            new List<String>{ 'Service_Agent' }
        );
        System.runAs(new User(Id = UserInfo.getUserId())) {
            TestDataFactory.grantBypassPermission(loader.Id);
        }

        Case c = TestDataFactory.buildIncomingCase(
            'Email',
            'Liga Kalnina',
            'liga@example.com'
        );
        Test.startTest();
        System.runAs(loader) {
            // A data load writes the supplied fields directly, like Web-to-Case does
            Database.insert(c, AccessLevel.SYSTEM_MODE);
        }
        Test.stopTest();

        c = [
            SELECT AccountId, First_Response_Due__c
            FROM Case
            WHERE Id = :c.Id
        ];
        Assert.isNull(
            c.AccountId,
            'Matching should not run for a user with the bypass permission'
        );
        Assert.isNotNull(
            c.First_Response_Due__c,
            'Phase 1 First Response Due should still be set'
        );
        Assert.areEqual(
            0,
            [SELECT COUNT() FROM Account],
            'No Person Account should be created when bypassed'
        );
    }

    @IsTest
    static void shouldMatchCreateAndFlag_WhenCasesInsertedInBulk() {
        insert new List<Account>{
            TestDataFactory.buildPersonAccount(
                'Anna',
                'Ozola',
                'anna@example.com'
            ),
            TestDataFactory.buildPersonAccount(
                'Tom',
                'Kemp',
                'kemp.family@example.com'
            ),
            TestDataFactory.buildPersonAccount(
                'Sara',
                'Kemp',
                'kemp.family@example.com'
            )
        };

        List<Case> cases = new List<Case>();
        for (Integer i = 0; i < BULK_SIZE; i++) {
            Integer kind = Math.mod(i, 3);
            if (kind == 0) {
                cases.add(
                    TestDataFactory.buildIncomingCase(
                        'Email',
                        'Anna Ozola',
                        'anna@example.com'
                    )
                );
            } else if (kind == 1) {
                cases.add(
                    TestDataFactory.buildIncomingCase(
                        'Web',
                        'New Customer' + i,
                        'new' + i + '@example.com'
                    )
                );
            } else {
                cases.add(
                    TestDataFactory.buildIncomingCase(
                        'Email',
                        'Kemp',
                        'kemp.family@example.com'
                    )
                );
            }
        }

        Test.startTest();
        insert cases;
        Test.stopTest();

        Integer linkedToAnna = 0;
        Integer linkedToNew = 0;
        Integer flagged = 0;
        Id annaId = [
            SELECT Id
            FROM Account
            WHERE PersonEmail = 'anna@example.com'
        ]
        .Id;
        for (Case c : [
            SELECT AccountId, SuppliedEmail, Is_Customer_Match_Needed__c
            FROM Case
        ]) {
            if (
                c.SuppliedEmail == 'anna@example.com' &&
                c.AccountId == annaId
            ) {
                linkedToAnna++;
            } else if (
                c.SuppliedEmail.startsWith('new') && c.AccountId != null
            ) {
                linkedToNew++;
            } else if (c.Is_Customer_Match_Needed__c && c.AccountId == null) {
                flagged++;
            }
        }
        Assert.areEqual(
            84,
            linkedToAnna,
            'Every case from the known customer should be linked'
        );
        Assert.areEqual(
            83,
            linkedToNew,
            'Every case from a new sender should be linked to a new customer'
        );
        Assert.areEqual(
            83,
            flagged,
            'Every case from the shared email should be flagged'
        );
        Assert.areEqual(
            3 + 83,
            [SELECT COUNT() FROM Account WHERE IsPersonAccount = TRUE],
            'One new Person Account per new sender'
        );
    }

    @IsTest
    static void shouldShareOneNewCustomer_WhenSameUnknownSenderWritesTwice() {
        List<Case> cases = new List<Case>{
            TestDataFactory.buildIncomingCase(
                'Email',
                'Liga Kalnina',
                'liga@example.com'
            ),
            TestDataFactory.buildIncomingCase(
                'Email',
                'Liga Kalnina',
                'LIGA@example.com'
            )
        };
        Test.startTest();
        insert cases;
        Test.stopTest();

        Assert.areEqual(
            1,
            [SELECT COUNT() FROM Account],
            'Both cases should share one new Person Account'
        );
        Id customerId = [SELECT Id FROM Account].Id;
        Assert.areEqual(
            2,
            [SELECT COUNT() FROM Case WHERE AccountId = :customerId],
            'Both cases should be linked to the same customer'
        );
    }

    @IsTest
    static void shouldCreateCustomer_WhenServiceAgentCreatesWebCase() {
        User agent = TestDataFactory.createUserWithPermissionSets(
            new List<String>{ 'Service_Agent' }
        );
        Case c = TestDataFactory.buildIncomingCase(
            'Web',
            'Liga Kalnina',
            'liga@example.com'
        );

        Test.startTest();
        System.runAs(agent) {
            // Supplied* fields are written by Web-to-Case itself, not through the agent's field access
            Database.insert(c, AccessLevel.SYSTEM_MODE);
        }
        Test.stopTest();

        c = [
            SELECT AccountId, Is_Customer_Match_Needed__c
            FROM Case
            WHERE Id = :c.Id
        ];
        Assert.isNotNull(
            c.AccountId,
            'Matching should work for a Service_Agent user without Account create access'
        );
        System.runAs(agent) {
            Assert.isTrue(
                Schema.SObjectType.Case.fields.Is_Customer_Match_Needed__c.isAccessible(),
                'Service_Agent should be able to read Customer Match Needed'
            );
            Assert.isTrue(
                Schema.SObjectType.Case.fields.Is_Customer_Match_Needed__c.isUpdateable(),
                'Service_Agent should be able to clear Customer Match Needed'
            );
        }
    }
}
