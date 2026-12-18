@IsTest
private class KnowledgeSuggestionServiceTest {
    @IsTest
    static void shouldBuildSearchTermsFromMeaningfulWords() {
        String terms = KnowledgeSuggestionService.buildSearchTerms(
            'Hello, please help: my REFUND for the kettle! Refund still missing?'
        );
        Assert.areEqual(
            'refund OR kettle OR missing',
            terms,
            'Stop words, short words and repeats are removed'
        );
    }

    @IsTest
    static void shouldLimitSearchTermsToEight() {
        String terms = KnowledgeSuggestionService.buildSearchTerms(
            'alpha bravo charlie delta echoes foxtrot golfer hotel india juliet'
        );
        Assert.areEqual(
            8,
            terms.split(' OR ').size(),
            'At most 8 search terms are used'
        );
    }

    @IsTest
    static void shouldReturnNullTerms_WhenNothingUsable() {
        Assert.isNull(
            KnowledgeSuggestionService.buildSearchTerms(null),
            'Blank text gives no terms'
        );
        Assert.isNull(
            KnowledgeSuggestionService.buildSearchTerms('Hi, can you help?'),
            'Only short or stop words gives no terms'
        );
    }

    @IsTest
    static void shouldRankSameCategoryFirst() {
        Knowledge__kav billingSearched = TestDataFactory.createPublishedArticle(
            'Charged twice for an order',
            'Billing and Payment'
        );
        Knowledge__kav orderSearched = TestDataFactory.createPublishedArticle(
            'Order delivery times',
            'Order and Delivery'
        );
        Knowledge__kav billingOther = TestDataFactory.createPublishedArticle(
            'Invoice request',
            'Billing and Payment'
        );
        Test.setFixedSearchResults(
            new List<Id>{ orderSearched.Id, billingSearched.Id }
        );

        Case c = new Case(
            Subject = 'Charged twice for order',
            AI_Category__c = 'Billing and Payment'
        );
        Test.startTest();
        List<Knowledge__kav> result = new KnowledgeSuggestionService()
            .suggest(c, 5);
        Test.stopTest();

        Assert.areEqual(
            3,
            result.size(),
            'All three articles should be suggested'
        );
        Assert.areEqual(
            billingSearched.Id,
            result[0].Id,
            'Found articles in the same category come first'
        );
        Assert.areEqual(
            billingOther.Id,
            result[1].Id,
            'Other articles in the same category come next'
        );
        Assert.areEqual(
            orderSearched.Id,
            result[2].Id,
            'Found articles in other categories come last'
        );
    }

    @IsTest
    static void shouldRespectMaxResults() {
        List<Id> ids = new List<Id>();
        for (Integer i = 0; i < 4; i++) {
            ids.add(
                TestDataFactory.createPublishedArticle(
                        'Delivery question ' + i,
                        'Order and Delivery'
                    )
                    .Id
            );
        }
        Test.setFixedSearchResults(ids);

        Test.startTest();
        List<Knowledge__kav> result = new KnowledgeSuggestionService()
            .suggest(
                new Case(
                    Subject = 'Delivery question',
                    AI_Category__c = 'Order and Delivery'
                ),
                2
            );
        Test.stopTest();

        Assert.areEqual(
            2,
            result.size(),
            'No more than the maximum number of articles is returned'
        );
    }

    @IsTest
    static void shouldReturnNothing_WhenNoTermsAndNoCategory() {
        Test.startTest();
        List<Knowledge__kav> result = new KnowledgeSuggestionService()
            .suggest(new Case(Subject = 'Hi'), 5);
        Test.stopTest();
        Assert.isTrue(
            result.isEmpty(),
            'No suggestions without search terms or category'
        );
    }
}
