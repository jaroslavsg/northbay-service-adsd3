/**
 * Captures missing knowledge from a closed case as a Draft FAQ article
 * (NB3-16). Called by the guided close wizard (Flow Case_Close_Guided). AI
 * writes the title, summary and answer from the case and the agent's
 * resolution notes; when AI is not available the resolution notes are used.
 * Articles are never published here.
 *
 * Declared without sharing on purpose: agents may create draft articles from
 * their cases but don't manage the knowledge base; the draft is created in
 * system mode and only a Knowledge_Manager can publish it.
 */
public without sharing class KnowledgeDraftService {
    @TestVisible
    private static final String TEMPLATE_NAME = 'Knowledge_Article_Draft';
    private static final String RECORD_TYPE = 'FAQ';
    private static final String LANGUAGE = 'en_US';
    private static final Integer TITLE_LENGTH = 255;
    private static final Integer SUMMARY_LENGTH = 1000;
    private static final Integer URL_NAME_LENGTH = 200;

    /** Input from the wizard. */
    public class Request {
        @InvocableVariable(label='Case ID' required=true)
        public Id caseId;
        @InvocableVariable(label='Resolution Notes' required=true)
        public String resolutionNotes;
    }

    /** Output to the wizard. */
    public class Result {
        @InvocableVariable(label='Draft Article ID')
        public Id draftArticleId;
        @InvocableVariable(label='AI Used')
        public Boolean aiUsed = false;
        @InvocableVariable(label='Message')
        public String message;
    }

    /**
     * Creates one Draft FAQ article per request.
     * @param requests case and resolution notes
     * @return the draft article and whether AI wrote it, in request order
     */
    @InvocableMethod(
        label='Create Draft Knowledge Article'
        description='Creates a Draft FAQ article from a closed case and its resolution notes, written by AI when available.'
        category='Knowledge'
    )
    public static List<Result> createDrafts(List<Request> requests) {
        Set<Id> caseIds = new Set<Id>();
        for (Request r : requests) {
            caseIds.add(r.caseId);
        }
        Map<Id, Case> cases = new Map<Id, Case>(
            [
                SELECT Id, CaseNumber, Subject, AI_Category__c
                FROM Case
                WHERE Id IN :caseIds
            ]
        );
        AiGateway gateway = AiGateways.get();
        Id recordTypeId = Schema.SObjectType.Knowledge__kav.getRecordTypeInfosByDeveloperName()
            .get(RECORD_TYPE)
            .getRecordTypeId();

        List<Knowledge__kav> drafts = new List<Knowledge__kav>();
        List<Result> results = new List<Result>();
        for (Request r : requests) {
            Case c = cases.get(r.caseId);
            Result result = new Result();
            Map<String, Object> article = null;
            try {
                article = parseObject(
                    gateway.generate(
                        TEMPLATE_NAME,
                        new Map<String, Object>{
                            'SupportCase' => r.caseId,
                            'ResolutionNotes' => r.resolutionNotes
                        }
                    )
                );
                result.aiUsed = true;
            } catch (Exception e) {
                result.message = Label.Case_Close_AI_Unavailable;
            }
            drafts.add(buildDraft(c, r.resolutionNotes, article, recordTypeId));
            results.add(result);
        }
        insert as system drafts;
        for (Integer i = 0; i < drafts.size(); i++) {
            results[i].draftArticleId = drafts[i].Id;
        }
        return results;
    }

    @TestVisible
    private static Knowledge__kav buildDraft(
        Case c,
        String resolutionNotes,
        Map<String, Object> article,
        Id recordTypeId
    ) {
        String notes = resolutionNotes == null ? '' : resolutionNotes.trim();
        String title = text(article, 'title');
        String summary = text(article, 'summary');
        String answer = text(article, 'answer');
        Boolean aiWritten =
            String.isNotBlank(title) && String.isNotBlank(answer);
        if (!aiWritten) {
            title = String.isBlank(c.Subject) ? notes.left(80) : c.Subject;
            summary = notes;
            answer = notes;
        }
        return new Knowledge__kav(
            RecordTypeId = recordTypeId,
            Language = LANGUAGE,
            Title = title.left(TITLE_LENGTH),
            UrlName = urlName(title, c.CaseNumber),
            Summary = summary == null ? null : summary.left(SUMMARY_LENGTH),
            Answer__c = toHtml(answer),
            Category__c = c.AI_Category__c,
            Source_Case__c = c.Id,
            Is_AI_Generated__c = aiWritten
        );
    }

    @TestVisible
    private static String urlName(String title, String caseNumber) {
        String slug = title.toLowerCase()
            .replaceAll('[^a-z0-9]+', '-')
            .replaceAll('^-+|-+$', '');
        return (slug.left(URL_NAME_LENGTH - 12) +
            '-case-' +
            caseNumber)
            .replaceAll('^-+', '');
    }

    private static Map<String, Object> parseObject(String answer) {
        Integer startIdx = answer == null ? -1 : answer.indexOf('{');
        Integer endIdx = answer == null ? -1 : answer.lastIndexOf('}');
        if (startIdx < 0 || endIdx < startIdx) {
            throw new AiGatewayException('AI answer is not JSON.');
        }
        return (Map<String, Object>) JSON.deserializeUntyped(
            answer.substring(startIdx, endIdx + 1)
        );
    }

    private static String text(Map<String, Object> article, String key) {
        if (article == null || article.get(key) == null) {
            return null;
        }
        return String.valueOf(article.get(key)).trim();
    }

    private static String toHtml(String text) {
        List<String> paragraphs = new List<String>();
        for (String paragraph : text.trim().split('\\n\\s*\\n')) {
            paragraphs.add(
                '<p>' +
                    paragraph.trim().escapeHtml4().replace('\n', '<br>') +
                    '</p>'
            );
        }
        return String.join(paragraphs, '');
    }
}
