/**
 * Entry point for the AI-assisted case page components (NB3-15): customer
 * snapshot, re-run of AI triage, knowledge suggestions, attaching articles and
 * the AI reply draft. Runs with sharing and user-mode queries; every input is
 * validated.
 */
public with sharing class CaseAssistController {
    @TestVisible
    private static final String REPLY_TEMPLATE = 'Case_Reply_Draft';
    private static final Integer REPLY_ARTICLES = 3;
    private static final Integer ARTICLE_TEXT_LENGTH = 1500;

    /** Customer details shown in the customer panel. */
    public class CustomerSnapshot {
        @AuraEnabled
        public Id accountId;
        @AuraEnabled
        public String name;
        @AuraEnabled
        public String customerNumber;
        @AuraEnabled
        public String email;
        @AuraEnabled
        public String phone;
        @AuraEnabled
        public Boolean isVip = false;
        @AuraEnabled
        public Integer openCases = 0;
        @AuraEnabled
        public Integer totalCases = 0;
        @AuraEnabled
        public Boolean matchNeeded = false;
    }

    /** One suggested article. */
    public class ArticleSuggestion {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public Id knowledgeArticleId;
        @AuraEnabled
        public String title;
        @AuraEnabled
        public String summary;
        @AuraEnabled
        public String category;
        @AuraEnabled
        public Boolean sameCategory = false;
        @AuraEnabled
        public Boolean attached = false;
    }

    /**
     * Customer details and case counts for the case's account.
     * @param caseId the case
     * @return the snapshot; accountId is null when no customer is linked
     */
    @AuraEnabled(cacheable=true)
    public static CustomerSnapshot getCustomerSnapshot(Id caseId) {
        Case c = loadCase(caseId);
        CustomerSnapshot snapshot = new CustomerSnapshot();
        snapshot.matchNeeded = c.Is_Customer_Match_Needed__c;
        if (c.AccountId == null) {
            return snapshot;
        }
        Account a = [
            SELECT
                Id,
                Name,
                Customer_Number__c,
                PersonEmail,
                Phone,
                PersonMobilePhone,
                VIP__pc
            FROM Account
            WHERE Id = :c.AccountId
            WITH USER_MODE
        ];
        snapshot.accountId = a.Id;
        snapshot.name = a.Name;
        snapshot.customerNumber = a.Customer_Number__c;
        snapshot.email = a.PersonEmail;
        snapshot.phone = String.isNotBlank(a.Phone)
            ? a.Phone
            : a.PersonMobilePhone;
        snapshot.isVip = a.VIP__pc == true;
        for (AggregateResult row : [
            SELECT IsClosed, COUNT(Id) total
            FROM Case
            WHERE AccountId = :a.Id
            WITH USER_MODE
            GROUP BY IsClosed
        ]) {
            Integer total = (Integer) row.get('total');
            snapshot.totalCases += total;
            if (row.get('IsClosed') == false) {
                snapshot.openCases += total;
            }
        }
        return snapshot;
    }

    /**
     * Runs AI triage again for the case (NB3-13).
     * @param caseId the case
     */
    @AuraEnabled
    public static void retriage(Id caseId) {
        loadCase(caseId);
        new CaseTriageService().triage(new List<Id>{ caseId });
    }

    /**
     * Published articles that fit the case, same AI category first.
     * @param caseId the case
     * @param aiCategory the case's current AI category (refreshes the cache when it changes)
     * @return up to 5 suggestions, attached ones marked
     */
    @AuraEnabled(cacheable=true)
    public static List<ArticleSuggestion> suggestArticles(
        Id caseId,
        String aiCategory
    ) {
        Case c = loadCase(caseId);
        Set<Id> attached = new Set<Id>();
        for (CaseArticle ca : [
            SELECT KnowledgeArticleId
            FROM CaseArticle
            WHERE CaseId = :caseId
            WITH USER_MODE
        ]) {
            attached.add(ca.KnowledgeArticleId);
        }
        List<ArticleSuggestion> suggestions = new List<ArticleSuggestion>();
        for (
            Knowledge__kav k : new KnowledgeSuggestionService()
                .suggest(c, KnowledgeSuggestionService.DEFAULT_MAX_RESULTS)
        ) {
            ArticleSuggestion s = new ArticleSuggestion();
            s.id = k.Id;
            s.knowledgeArticleId = k.KnowledgeArticleId;
            s.title = k.Title;
            s.summary = k.Summary;
            s.category = k.Category__c;
            s.sameCategory =
                String.isNotBlank(c.AI_Category__c) &&
                k.Category__c == c.AI_Category__c;
            s.attached = attached.contains(k.KnowledgeArticleId);
            suggestions.add(s);
        }
        return suggestions;
    }

    /**
     * Links an article to the case. Does nothing if it is already linked.
     * @param caseId the case
     * @param knowledgeArticleId the article (KnowledgeArticleId, prefix kA0)
     */
    @AuraEnabled
    public static void attachArticle(Id caseId, Id knowledgeArticleId) {
        loadCase(caseId);
        if (!isKnowledgeArticleId(knowledgeArticleId)) {
            throw newError(Label.Case_Assist_Error_Invalid_Article);
        }
        Integer existing = [
            SELECT COUNT()
            FROM CaseArticle
            WHERE CaseId = :caseId AND KnowledgeArticleId = :knowledgeArticleId
            WITH USER_MODE
        ];
        if (existing == 0) {
            Database.insert(
                new CaseArticle(
                    CaseId = caseId,
                    KnowledgeArticleId = knowledgeArticleId
                ),
                AccessLevel.USER_MODE
            );
        }
    }

    /**
     * Drafts an English reply with AI from the case and the best matching
     * articles, saves it in AI Reply Draft and returns it. Nothing is sent.
     * @param caseId the case
     * @return the draft as HTML
     */
    @AuraEnabled
    public static String generateReplyDraft(Id caseId) {
        Case c = loadCase(caseId);
        List<Knowledge__kav> articles = new KnowledgeSuggestionService()
            .suggest(c, REPLY_ARTICLES);
        String text;
        try {
            text = AiGateways.get()
                .generate(
                    REPLY_TEMPLATE,
                    new Map<String, Object>{
                        'SupportCase' => c.Id,
                        'CustomerName' => customerFirstName(c),
                        'KnowledgeContext' => knowledgeContext(articles)
                    }
                );
        } catch (AiGatewayException e) {
            throw newError(Label.Case_Assist_Error_AI_Unavailable);
        }
        String html = toHtml(text);
        Database.update(
            new Case(Id = c.Id, AI_Reply_Draft__c = html),
            AccessLevel.USER_MODE
        );
        return html;
    }

    private static Boolean isKnowledgeArticleId(Id recordId) {
        // Lightning Knowledge article IDs belong to Knowledge__ka
        return recordId != null &&
            recordId.getSObjectType() ==
            Knowledge__kav.KnowledgeArticleId.getDescribe().getReferenceTo()[0];
    }

    private static Case loadCase(Id caseId) {
        if (caseId == null || caseId.getSObjectType() != Case.SObjectType) {
            throw newError(Label.Case_Assist_Error_Invalid_Case);
        }
        List<Case> cases = [
            SELECT
                Id,
                Subject,
                AccountId,
                Is_Customer_Match_Needed__c,
                AI_Summary__c,
                AI_Category__c,
                SuppliedName,
                Contact.FirstName
            FROM Case
            WHERE Id = :caseId
            WITH USER_MODE
        ];
        if (cases.isEmpty()) {
            throw newError(Label.Case_Assist_Error_Invalid_Case);
        }
        return cases[0];
    }

    @TestVisible
    private static String customerFirstName(Case c) {
        if (c.Contact != null && String.isNotBlank(c.Contact.FirstName)) {
            return c.Contact.FirstName;
        }
        if (String.isNotBlank(c.SuppliedName)) {
            return c.SuppliedName.normalizeSpace().substringBefore(' ');
        }
        return '';
    }

    @TestVisible
    private static String knowledgeContext(List<Knowledge__kav> articles) {
        if (articles.isEmpty()) {
            return 'No matching knowledge articles were found.';
        }
        List<String> parts = new List<String>();
        for (Knowledge__kav k : articles) {
            String answer = k.Answer__c == null
                ? ''
                : k.Answer__c.stripHtmlTags().left(ARTICLE_TEXT_LENGTH);
            parts.add(
                'Article: ' +
                    k.Title +
                    '\nSummary: ' +
                    (k.Summary == null ? '' : k.Summary) +
                    '\nAnswer: ' +
                    answer
            );
        }
        return String.join(parts, '\n\n');
    }

    @TestVisible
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

    private static AuraHandledException newError(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }
}
