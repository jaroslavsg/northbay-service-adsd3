@IsTest
private class CaseEmailDefaultsHandlerTest {
    private static Case createCase(String draft) {
        Case c = TestDataFactory.buildIncomingCase('Phone', null, null);
        c.AI_Reply_Draft__c = draft;
        insert c;
        return c;
    }

    @IsTest
    static void shouldPutDraftIntoEmailBody() {
        Case c = createCase('<p>Hi Anna,</p><p>We refunded the charge.</p>');
        QuickAction.SendEmailQuickActionDefaults defaults = Test.newSendEmailQuickActionDefaults(
            c.Id,
            null
        );

        Test.startTest();
        CaseEmailDefaultsHandler.applyDraft(defaults);
        Test.stopTest();

        EmailMessage email = (EmailMessage) defaults.getTargetSObject();
        Assert.areEqual(
            '<p>Hi Anna,</p><p>We refunded the charge.</p>',
            email.HtmlBody,
            'The AI draft should become the email body with its paragraphs'
        );
    }

    @IsTest
    static void shouldLeaveBodyEmpty_WhenNoDraft() {
        Case c = createCase(null);
        QuickAction.SendEmailQuickActionDefaults defaults = Test.newSendEmailQuickActionDefaults(
            c.Id,
            null
        );

        CaseEmailDefaultsHandler.applyDraft(defaults);

        Assert.isNull(
            ((EmailMessage) defaults.getTargetSObject()).HtmlBody,
            'Without a draft the body stays empty'
        );
    }

    @IsTest
    static void shouldIgnoreOtherEmailActions() {
        Case c = createCase('<p>Draft</p>');
        QuickAction.SendEmailQuickActionDefaults defaults = Test.newSendEmailQuickActionDefaults(
            c.Id,
            null
        );
        Assert.areNotEqual(
            CaseEmailDefaultsHandler.REPLY_ACTION,
            defaults.getActionName(),
            'The test defaults represent another email action'
        );

        new CaseEmailDefaultsHandler()
            .onInitDefaults(
                new List<QuickAction.QuickActionDefaults>{ defaults }
            );

        Assert.isNull(
            ((EmailMessage) defaults.getTargetSObject()).HtmlBody,
            'Other email actions are not changed'
        );
    }

    @IsTest
    static void shouldIgnoreNonCaseContext() {
        Account a = TestDataFactory.buildPersonAccount(
            'A',
            'B',
            'ab@example.com'
        );
        insert a;
        QuickAction.SendEmailQuickActionDefaults defaults = Test.newSendEmailQuickActionDefaults(
            a.Id,
            null
        );

        CaseEmailDefaultsHandler.applyDraft(defaults);

        Assert.isNull(
            ((EmailMessage) defaults.getTargetSObject()).HtmlBody,
            'Emails from other records are not changed'
        );
    }
}
