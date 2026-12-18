/**
 * Background job that runs AI triage for up to 10 cases (NB3-13) and then
 * starts the next job for any cases handed over by CaseTriageService.enqueue.
 */
public with sharing class CaseTriageQueueable implements Queueable, Database.AllowsCallouts {
    @TestVisible
    private final List<Id> caseIds;
    @TestVisible
    private final List<Id> carryOver;

    /**
     * @param caseIds cases to triage in this job
     * @param carryOver cases for the following jobs (empty when none)
     */
    public CaseTriageQueueable(List<Id> caseIds, List<Id> carryOver) {
        this.caseIds = caseIds;
        this.carryOver = carryOver == null ? new List<Id>() : carryOver;
    }

    /**
     * Triages this job's cases, then chains the remaining cases.
     * @param context queueable context
     */
    public void execute(QueueableContext context) {
        new CaseTriageService().triage(caseIds);
        CaseTriageQueueable next = nextJob();
        // Apex tests can't chain queueable jobs; chaining is only needed for
        // bursts above 400 cases in one transaction.
        if (next != null && !Test.isRunningTest()) {
            System.enqueueJob(next);
        }
    }

    /**
     * Builds the job for the next 10 carried-over cases.
     * @return the next job, or null when no cases are left
     */
    @TestVisible
    private CaseTriageQueueable nextJob() {
        if (carryOver.isEmpty()) {
            return null;
        }
        List<Id> remaining = new List<Id>(carryOver);
        List<Id> next = new List<Id>();
        while (
            !remaining.isEmpty() &&
            next.size() < CaseTriageService.CASES_PER_JOB
        ) {
            next.add(remaining.remove(0));
        }
        return new CaseTriageQueueable(next, remaining);
    }
}
