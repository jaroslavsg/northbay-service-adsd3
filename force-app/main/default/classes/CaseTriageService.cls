/**
 * AI triage for new cases (NB3-13): category, sentiment, priority, summary and
 * routing between the General and Complaints queues.
 *
 * Declared without sharing on purpose: triage is system automation. It runs
 * asynchronously as the user who created the case (often the default case
 * user) and must be able to read the customer's VIP flag and hand the case to
 * a queue. Callers that act for an agent (CaseAssistController) check the
 * agent's access to the case first.
 */
public without sharing class CaseTriageService {
    @TestVisible
    private static final String TEMPLATE_NAME = 'Case_Triage';
    // Template input name; "Case" can't be used because it is a reserved word
    @TestVisible
    private static final String TEMPLATE_INPUT = 'SupportCase';
    public static final Integer CASES_PER_JOB = 10;
    @TestVisible
    private static final Integer MAX_JOBS_PER_TRANSACTION = 40;

    public static final String STATUS_PENDING = 'Pending';
    public static final String STATUS_COMPLETED = 'Completed';
    public static final String STATUS_FAILED = 'Failed';

    private static final String QUEUE_GENERAL = 'General';
    private static final String QUEUE_COMPLAINTS = 'Complaints';
    private static final String CATEGORY_COMPLAINT = 'Complaint';
    private static final String DEFAULT_CATEGORY = 'General Inquiry';
    private static final String DEFAULT_SENTIMENT = 'Neutral';
    private static final String DEFAULT_PRIORITY = 'Medium';
    private static final String PRIORITY_HIGH = 'High';
    private static final String SENTIMENT_NEGATIVE = 'Negative';
    private static final String SENTIMENT_VERY_NEGATIVE = 'Very Negative';

    private final AiGateway gateway;

    public CaseTriageService() {
        this(AiGateways.get());
    }

    @TestVisible
    private CaseTriageService(AiGateway gateway) {
        this.gateway = gateway;
    }

    /**
     * Starts background triage jobs for new cases: one job per 10 cases, up to
     * 40 jobs; any remaining cases go to the last job, which chains the rest.
     * @param caseIds IDs of the cases to triage
     */
    public static void enqueue(List<Id> caseIds) {
        if (caseIds == null || caseIds.isEmpty()) {
            return;
        }
        List<Id> remaining = new List<Id>(caseIds);
        Integer jobs = 0;
        while (!remaining.isEmpty()) {
            jobs++;
            Boolean lastJob = jobs == MAX_JOBS_PER_TRANSACTION;
            List<Id> chunk = new List<Id>();
            while (!remaining.isEmpty() && chunk.size() < CASES_PER_JOB) {
                chunk.add(remaining.remove(0));
            }
            List<Id> carryOver = lastJob ? remaining : new List<Id>();
            System.enqueueJob(new CaseTriageQueueable(chunk, carryOver));
            if (lastJob) {
                break;
            }
        }
    }

    /**
     * Runs AI triage now for the given cases and saves the results. All AI calls
     * are made before the single update.
     * @param caseIds IDs of the cases to triage
     * @return the updated cases
     */
    public List<Case> triage(List<Id> caseIds) {
        List<Case> cases = [
            SELECT Id, Priority, OwnerId, CreatedDate, Account.VIP__pc
            FROM Case
            WHERE Id IN :caseIds
        ];
        Map<Id, String> answers = new Map<Id, String>();
        Map<Id, String> errors = new Map<Id, String>();
        for (Case c : cases) {
            try {
                answers.put(
                    c.Id,
                    gateway.generate(
                        TEMPLATE_NAME,
                        new Map<String, Object>{ TEMPLATE_INPUT => c.Id }
                    )
                );
            } catch (Exception e) {
                errors.put(c.Id, e.getMessage());
            }
        }

        Map<String, Id> queueIds = queueIdsByName();
        List<Case> updates = new List<Case>();
        for (Case c : cases) {
            Case result;
            if (errors.containsKey(c.Id)) {
                result = failed(c.Id, errors.get(c.Id));
            } else {
                try {
                    result = applyResult(
                        c,
                        parseAnswer(answers.get(c.Id)),
                        queueIds
                    );
                } catch (Exception e) {
                    result = failed(c.Id, e.getMessage());
                }
            }
            updates.add(result);
        }
        saveResults(updates);
        return updates;
    }

    /**
     * Saves the triage results. Cases whose result can't be saved (for example
     * a validation rule) are saved again as Failed with the error, so they show
     * up in the "AI triage failed" list view instead of staying Pending.
     * @param updates triage results
     */
    @TestVisible
    private static void saveResults(List<Case> updates) {
        List<Database.SaveResult> results = Database.update(updates, false);
        List<Case> retries = new List<Case>();
        for (Integer i = 0; i < results.size(); i++) {
            if (!results[i].isSuccess()) {
                retries.add(
                    failed(
                        updates[i].Id,
                        'Could not save the AI result: ' +
                        results[i].getErrors()[0].getMessage()
                    )
                );
            }
        }
        if (!retries.isEmpty()) {
            Database.update(retries, false);
        }
    }

    @TestVisible
    private static Map<String, Object> parseAnswer(String answer) {
        if (String.isBlank(answer)) {
            throw new AiGatewayException('AI returned an empty answer.');
        }
        Integer startIdx = answer.indexOf('{');
        Integer endIdx = answer.lastIndexOf('}');
        if (startIdx < 0 || endIdx < startIdx) {
            throw new AiGatewayException('AI answer is not JSON.');
        }
        try {
            return (Map<String, Object>) JSON.deserializeUntyped(
                answer.substring(startIdx, endIdx + 1)
            );
        } catch (Exception e) {
            throw new AiGatewayException('AI answer is not valid JSON.');
        }
    }

    @TestVisible
    private static Case applyResult(
        Case original,
        Map<String, Object> answer,
        Map<String, Id> queueIds
    ) {
        String category = allowedOrDefault(
            answer.get('category'),
            Case.AI_Category__c,
            DEFAULT_CATEGORY
        );
        String sentiment = allowedOrDefault(
            answer.get('sentiment'),
            Case.AI_Sentiment__c,
            DEFAULT_SENTIMENT
        );
        String priority = allowedOrDefault(
            answer.get('priority'),
            Case.Priority,
            DEFAULT_PRIORITY
        );
        if (original.Account != null && original.Account.VIP__pc == true) {
            priority = PRIORITY_HIGH;
        }

        Case result = new Case(
            Id = original.Id,
            AI_Category__c = category,
            AI_Sentiment__c = sentiment,
            AI_Summary__c = truncate(answer.get('summary'), Case.AI_Summary__c),
            Priority = priority,
            AI_Triage_Status__c = STATUS_COMPLETED,
            AI_Triaged_On__c = System.now(),
            AI_Triage_Error__c = null
        );
        if (priority != original.Priority) {
            result.First_Response_Due__c = CaseTriggerHandler.firstResponseDue(
                priority,
                original.CreatedDate
            );
        }
        if (
            original.OwnerId == queueIds.get(QUEUE_GENERAL) &&
            queueIds.containsKey(QUEUE_COMPLAINTS) &&
            isComplaint(category, sentiment, priority)
        ) {
            result.OwnerId = queueIds.get(QUEUE_COMPLAINTS);
        }
        return result;
    }

    @TestVisible
    private static Boolean isComplaint(
        String category,
        String sentiment,
        String priority
    ) {
        return category == CATEGORY_COMPLAINT ||
            sentiment == SENTIMENT_VERY_NEGATIVE ||
            (sentiment == SENTIMENT_NEGATIVE &&
            priority == PRIORITY_HIGH);
    }

    private static Case failed(Id caseId, String message) {
        return new Case(
            Id = caseId,
            AI_Triage_Status__c = STATUS_FAILED,
            AI_Triaged_On__c = System.now(),
            AI_Triage_Error__c = truncate(message, Case.AI_Triage_Error__c)
        );
    }

    private static String allowedOrDefault(
        Object value,
        Schema.SObjectField field,
        String defaultValue
    ) {
        String text = value == null ? '' : String.valueOf(value).trim();
        for (
            Schema.PicklistEntry entry : field.getDescribe().getPicklistValues()
        ) {
            if (entry.isActive() && entry.getValue().equalsIgnoreCase(text)) {
                return entry.getValue();
            }
        }
        return defaultValue;
    }

    private static String truncate(Object value, Schema.SObjectField field) {
        if (value == null) {
            return null;
        }
        return String.valueOf(value).left(field.getDescribe().getLength());
    }

    private static Map<String, Id> queueIdsByName() {
        Map<String, Id> ids = new Map<String, Id>();
        for (Group queue : [
            SELECT Id, DeveloperName
            FROM Group
            WHERE
                Type = 'Queue'
                AND DeveloperName IN (:QUEUE_GENERAL, :QUEUE_COMPLAINTS)
        ]) {
            ids.put(queue.DeveloperName, queue.Id);
        }
        return ids;
    }
}
