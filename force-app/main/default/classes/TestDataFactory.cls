/**
 * Test data for Case automation tests. Creates records in memory or in the
 * database; never relies on org data.
 */
@IsTest
public class TestDataFactory {
    private static Integer userCounter = 0;

    /**
     * Builds a Person Account (not inserted).
     * @param firstName first name
     * @param lastName last name
     * @param email person email
     * @return the Person Account
     */
    public static Account buildPersonAccount(
        String firstName,
        String lastName,
        String email
    ) {
        return new Account(
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
                .get('PersonAccount')
                .getRecordTypeId(),
            FirstName = firstName,
            LastName = lastName,
            PersonEmail = email
        );
    }

    /**
     * Builds a case as Email-to-Case or Web-to-Case would (not inserted).
     * @param origin Email or Web
     * @param suppliedName sender name
     * @param suppliedEmail sender email
     * @return the case
     */
    public static Case buildIncomingCase(
        String origin,
        String suppliedName,
        String suppliedEmail
    ) {
        return new Case(
            Subject = 'Where is my order?',
            Description = 'I ordered last week and nothing has arrived.',
            Status = 'New',
            Priority = 'Medium',
            Origin = origin,
            SuppliedName = suppliedName,
            SuppliedEmail = suppliedEmail
        );
    }

    /**
     * Creates an active Standard User with the given permission sets.
     * @param permissionSetNames permission set API names to assign
     * @return the inserted user
     */
    public static User createUserWithPermissionSets(
        List<String> permissionSetNames
    ) {
        userCounter++;
        Profile standardProfile = [
            SELECT Id
            FROM Profile
            WHERE Name = 'Standard User'
            LIMIT 1
        ];
        String unique =
            String.valueOf(Datetime.now().getTime()) +
            String.valueOf(userCounter);
        User u = new User(
            ProfileId = standardProfile.Id,
            FirstName = 'Test',
            LastName = 'Agent' + userCounter,
            Alias = 'tagent' + userCounter,
            Email = 'test.agent' + unique + '@example.com',
            Username = 'test.agent' + unique + '@northbay.example.com',
            TimeZoneSidKey = 'Europe/Riga',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            UserPermissionsSupportUser = true
        );
        List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
        for (PermissionSet ps : [
            SELECT Id
            FROM PermissionSet
            WHERE Name IN :permissionSetNames
        ]) {
            assignments.add(
                new PermissionSetAssignment(PermissionSetId = ps.Id)
            );
        }
        // Setup records (users, permission sets) must be inserted in their own
        // runAs context, or later business record DML fails with MIXED_DML_OPERATION.
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert u;
            for (PermissionSetAssignment psa : assignments) {
                psa.AssigneeId = u.Id;
            }
            insert assignments;
        }
        return u;
    }

    /**
     * Gives a user the Bypass Case Automation custom permission through a
     * test-only permission set.
     * @param userId user to assign
     */
    public static void grantBypassPermission(Id userId) {
        CustomPermission bypass = [
            SELECT Id
            FROM CustomPermission
            WHERE DeveloperName = 'Bypass_Case_Automation'
            LIMIT 1
        ];
        // Setup records must be inserted in their own runAs context (see above)
        System.runAs(new User(Id = UserInfo.getUserId())) {
            PermissionSet ps = new PermissionSet(
                Name = 'Test_Bypass_' +
                    String.valueOf(Datetime.now().getTime()),
                Label = 'Test Bypass'
            );
            insert ps;
            insert new SetupEntityAccess(
                ParentId = ps.Id,
                SetupEntityId = bypass.Id
            );
            insert new PermissionSetAssignment(
                AssigneeId = userId,
                PermissionSetId = ps.Id
            );
        }
    }

    /**
     * Builds a syntactically valid Case ID that doesn't exist (for tests that
     * only count jobs).
     * @param index number to make the ID unique
     * @return a fake Case ID
     */
    public static Id fakeCaseId(Integer index) {
        String suffix = String.valueOf(index + 1).leftPad(12, '0');
        return Id.valueOf(
            Case.SObjectType.getDescribe().getKeyPrefix() + suffix
        );
    }

    /**
     * Creates and publishes a knowledge article (FAQ).
     * @param title article title (also used for the URL Name)
     * @param category Service Category value
     * @return the published article version with KnowledgeArticleId
     */
    public static Knowledge__kav createPublishedArticle(
        String title,
        String category
    ) {
        Knowledge__kav draft = new Knowledge__kav(
            Title = title,
            UrlName = 'test-' +
                title.toLowerCase().replaceAll('[^a-z0-9]+', '-') +
                '-' +
                String.valueOf(Crypto.getRandomInteger()).replace('-', ''),
            Summary = 'Summary of ' + title,
            Answer__c = '<p>Answer for ' + title + '</p>',
            Category__c = category,
            Language = 'en_US',
            RecordTypeId = Schema.SObjectType.Knowledge__kav.getRecordTypeInfosByDeveloperName()
                .get('FAQ')
                .getRecordTypeId()
        );
        insert draft;
        draft = [
            SELECT Id, KnowledgeArticleId
            FROM Knowledge__kav
            WHERE Id = :draft.Id
        ];
        KbManagement.PublishingService.publishArticle(
            draft.KnowledgeArticleId,
            true
        );
        return [
            SELECT Id, KnowledgeArticleId, Title, Category__c, PublishStatus
            FROM Knowledge__kav
            WHERE
                KnowledgeArticleId = :draft.KnowledgeArticleId
                AND PublishStatus = 'Online'
        ];
    }
}
