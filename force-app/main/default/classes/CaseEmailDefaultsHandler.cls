/**
 * Fills the email body of the "Reply with AI Draft" action with the case's AI
 * reply draft as HTML, so paragraphs are kept (NB3-15). All other email actions
 * are left as they are. Registered as the Email Action default handler in
 * Support Settings.
 */
public with sharing class CaseEmailDefaultsHandler implements QuickAction.QuickActionDefaultsHandler {
    @TestVisible
    private static final String REPLY_ACTION = 'Case.Reply_With_AI_Draft';

    /**
     * Called when an agent opens an email action on a record.
     * @param defaults the action defaults to adjust
     */
    public void onInitDefaults(QuickAction.QuickActionDefaults[] defaults) {
        for (QuickAction.QuickActionDefaults d : defaults) {
            if (
                d instanceof QuickAction.SendEmailQuickActionDefaults &&
                d.getActionName() == REPLY_ACTION
            ) {
                applyDraft((QuickAction.SendEmailQuickActionDefaults) d);
            }
        }
    }

    /**
     * Puts the case's AI reply draft into the email body.
     * @param emailDefaults defaults of the reply action
     */
    @TestVisible
    private static void applyDraft(
        QuickAction.SendEmailQuickActionDefaults emailDefaults
    ) {
        Id caseId = emailDefaults.getContextId();
        if (caseId == null || caseId.getSObjectType() != Case.SObjectType) {
            return;
        }
        List<Case> cases = [
            SELECT AI_Reply_Draft__c
            FROM Case
            WHERE Id = :caseId
            WITH USER_MODE
        ];
        if (cases.isEmpty() || String.isBlank(cases[0].AI_Reply_Draft__c)) {
            return;
        }
        EmailMessage email = (EmailMessage) emailDefaults.getTargetSObject();
        email.HtmlBody = cases[0].AI_Reply_Draft__c;
        emailDefaults.setInsertTemplateBody(false);
        emailDefaults.setIgnoreTemplateSubject(true);
    }
}
