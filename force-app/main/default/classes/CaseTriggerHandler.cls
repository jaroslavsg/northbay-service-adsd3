/**
 * Trigger logic for Case.
 *
 * - First Response Due from Priority (NB3-4, phase 1)
 * - Customer matching for email and web cases (NB3-12)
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
        }
    }

    private void setFirstResponseDue(List<Case> cases) {
        Datetime now = System.now();
        for (Case c : cases) {
            Integer hours = RESPONSE_HOURS_BY_PRIORITY.get(c.Priority);
            if (hours != null) {
                c.First_Response_Due__c = now.addHours(hours);
            }
        }
    }

    /**
     * True when the running user has the Bypass Case Automation custom permission.
     * @return whether phase 2 case automation is skipped for this user
     */
    public static Boolean isBypassed() {
        return FeatureManagement.checkPermission(BYPASS_PERMISSION);
    }
}
