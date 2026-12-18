/**
 * Finds published knowledge articles that fit a case (NB3-15): a keyword search
 * on the subject and AI summary, with articles in the case's AI category first.
 * Runs in user mode, so agents only get articles they may read.
 */
public with sharing class KnowledgeSuggestionService {
    public static final Integer DEFAULT_MAX_RESULTS = 5;

    private static final Integer MAX_SEARCH_TERMS = 8;
    private static final Integer MIN_TERM_LENGTH = 4;
    private static final Integer SEARCH_LIMIT = 20;
    private static final String ONLINE = 'Online';
    private static final String LANGUAGE = 'en_US';
    private static final Set<String> STOP_WORDS = new Set<String>{
        'about',
        'after',
        'again',
        'also',
        'been',
        'before',
        'because',
        'could',
        'dear',
        'does',
        'from',
        'have',
        'hello',
        'help',
        'into',
        'just',
        'know',
        'like',
        'need',
        'please',
        'regards',
        'said',
        'some',
        'still',
        'thank',
        'thanks',
        'that',
        'their',
        'them',
        'there',
        'they',
        'this',
        'want',
        'were',
        'what',
        'when',
        'where',
        'which',
        'will',
        'with',
        'would',
        'your',
        'customer',
        'asks',
        'requests',
        'wants'
    };

    /**
     * Returns up to maxResults published articles for the case.
     * @param c case with Subject, AI_Summary__c and AI_Category__c
     * @param maxResults maximum number of articles
     * @return articles, best match first
     */
    public List<Knowledge__kav> suggest(Case c, Integer maxResults) {
        String category = c.AI_Category__c;
        List<Knowledge__kav> searched = search(
            buildSearchTerms(
                (c.Subject == null ? '' : c.Subject) +
                    ' ' +
                    (c.AI_Summary__c == null ? '' : c.AI_Summary__c)
            )
        );
        List<Knowledge__kav> sameCategory = String.isBlank(category)
            ? new List<Knowledge__kav>()
            : [
                  SELECT
                      Id,
                      KnowledgeArticleId,
                      Title,
                      Summary,
                      UrlName,
                      Category__c,
                      Answer__c
                  FROM Knowledge__kav
                  WHERE
                      PublishStatus = :ONLINE
                      AND Language = :LANGUAGE
                      AND Category__c = :category
                  WITH USER_MODE
                  ORDER BY LastPublishedDate DESC
                  LIMIT :maxResults
              ];

        List<Knowledge__kav> ranked = new List<Knowledge__kav>();
        Set<Id> added = new Set<Id>();
        for (Knowledge__kav k : searched) {
            if (k.Category__c == category) {
                addIfNew(ranked, added, k);
            }
        }
        for (Knowledge__kav k : sameCategory) {
            addIfNew(ranked, added, k);
        }
        for (Knowledge__kav k : searched) {
            addIfNew(ranked, added, k);
        }
        while (ranked.size() > maxResults) {
            ranked.remove(ranked.size() - 1);
        }
        return ranked;
    }

    /**
     * Turns free text into a safe SOSL search expression: up to 8 distinct
     * meaningful words joined with OR.
     * @param text text to search for
     * @return the search expression, or null when no usable word is found
     */
    @TestVisible
    private static String buildSearchTerms(String text) {
        if (String.isBlank(text)) {
            return null;
        }
        List<String> terms = new List<String>();
        for (
            String word : text.toLowerCase()
                .replaceAll('[^a-z0-9 ]', ' ')
                .normalizeSpace()
                .split(' ')
        ) {
            if (
                word.length() >= MIN_TERM_LENGTH &&
                !STOP_WORDS.contains(word) &&
                !terms.contains(word)
            ) {
                terms.add(word);
            }
            if (terms.size() == MAX_SEARCH_TERMS) {
                break;
            }
        }
        return terms.isEmpty() ? null : String.join(terms, ' OR ');
    }

    private static List<Knowledge__kav> search(String terms) {
        if (terms == null) {
            return new List<Knowledge__kav>();
        }
        // Terms contain only letters, digits and spaces (see buildSearchTerms)
        String sosl =
            'FIND \'' +
            terms +
            '\' IN ALL FIELDS RETURNING Knowledge__kav(Id, KnowledgeArticleId, Title, Summary, UrlName, Category__c, Answer__c ' +
            'WHERE PublishStatus = \'' +
            ONLINE +
            '\' AND Language = \'' +
            LANGUAGE +
            '\') LIMIT ' +
            SEARCH_LIMIT;
        List<List<SObject>> results = Search.query(sosl, AccessLevel.USER_MODE);
        return (List<Knowledge__kav>) results[0];
    }

    private static void addIfNew(
        List<Knowledge__kav> ranked,
        Set<Id> added,
        Knowledge__kav article
    ) {
        if (!added.contains(article.Id)) {
            ranked.add(article);
            added.add(article.Id);
        }
    }
}
