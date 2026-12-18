/**
 * Trigger logic for Case.
 *
 * - First Response Due from Priority (NB3-4, phase 1)
 * - Customer matching for email and web cases (NB3-12)
 * - AI triage: Pending status on insert, background triage after insert (NB3-13)
 *
 * Phase 2 logic is skipped for users with the Bypass_Case_Automation custom
 * permission (data loads). Phase 1 logic always runs.
 */
public with sharing class CaseTriggerHandler {

    private static final String BYPASS_PERMISSION = 'Bypass_Case_Automation';

    private static final Map<String, Integer> RESPONSE_HOURS_BY_PRIORITY = new Map<String, Integer>{
        'High' => 4,
        'Medium' => 8,
        'Low' => 24
    };

    public void beforeInsert(List<Case> newCases) {
        setFirstResponseDue(newCases);
        if (!isBypassed()) {
            new CaseCustomerMatchService().matchCustomers(newCases);
            markTriagePending(newCases);
        }
    }

    public void afterInsert(List<Case> newCases) {
        if (!isBypassed()) {
            CaseTriageService.enqueue(new List<Id>(new Map<Id, Case>(newCases).keySet()));
        }
    }

    private void setFirstResponseDue(List<Case> cases) {
        Datetime now = System.now();
        for (Case c : cases) {
            Datetime due = firstResponseDue(c.Priority, now);
            if (due != null) {
                c.First_Response_Due__c = due;
            }
        }
    }

    private void markTriagePending(List<Case> cases) {
        for (Case c : cases) {
            c.AI_Triage_Status__c = CaseTriageService.STATUS_PENDING;
        }
    }

    /**
     * First Response Due for a priority, counted in calendar hours from a start time
     * (High 4, Medium 8, Low 24). Shared by insert and AI triage.
     * @param priority case priority
     * @param fromTime start time, normally the case's created time
     * @return the due time, or null when the priority is blank or unknown
     */
    public static Datetime firstResponseDue(String priority, Datetime fromTime) {
        Integer hours = RESPONSE_HOURS_BY_PRIORITY.get(priority);
        return hours == null || fromTime == null ? null : fromTime.addHours(hours);
    }

    /**
     * True when the running user has the Bypass Case Automation custom permission.
     * @return whether phase 2 case automation is skipped for this user
     */
    public static Boolean isBypassed() {
        return FeatureManagement.checkPermission(BYPASS_PERMISSION);
    }
}
