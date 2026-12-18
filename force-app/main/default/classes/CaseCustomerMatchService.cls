/**
 * Links new email and web cases to the right Person Account (NB3-12).
 *
 * Runs in before insert, after Email-to-Case and Web-to-Case have done their own
 * contact matching. For each case with Origin Email or Web, a supplied email and
 * no contact:
 * - one Person Account with that email: the case is linked to it
 * - no Person Account: a new Person Account is created and linked
 * - several Person Accounts: the case is left unlinked and flagged
 *
 * Declared without sharing on purpose: intake runs as the default case user or
 * the agent creating the case, and matching must see every customer with the
 * email regardless of that user's record access, and must be able to create the
 * new customer. It only sets lookups on the cases being inserted.
 */
public without sharing class CaseCustomerMatchService {
    private static final Set<String> MATCHED_ORIGINS = new Set<String>{
        'Email',
        'Web'
    };
    private static final String PERSON_ACCOUNT_RECORD_TYPE = 'PersonAccount';
    private static final Integer MAX_NAME_LENGTH = 40;
    private static final Integer MAX_LAST_NAME_LENGTH = 80;

    /**
     * Links, creates or flags the customer for each eligible case.
     * @param newCases cases in Trigger.new (before insert)
     */
    public void matchCustomers(List<Case> newCases) {
        Map<String, List<Case>> casesByEmail = groupEligibleCasesByEmail(
            newCases
        );
        if (casesByEmail.isEmpty()) {
            return;
        }

        Map<String, List<Account>> accountsByEmail = findPersonAccounts(
            casesByEmail.keySet()
        );
        Map<String, Account> newAccountsByEmail = createMissingCustomers(
            casesByEmail,
            accountsByEmail
        );

        for (String email : casesByEmail.keySet()) {
            List<Account> matches = accountsByEmail.get(email);
            for (Case c : casesByEmail.get(email)) {
                if (matches == null) {
                    link(c, newAccountsByEmail.get(email));
                } else if (matches.size() == 1) {
                    link(c, matches[0]);
                } else {
                    c.Is_Customer_Match_Needed__c = true;
                }
            }
        }
    }

    private Map<String, List<Case>> groupEligibleCasesByEmail(
        List<Case> newCases
    ) {
        Map<String, List<Case>> casesByEmail = new Map<String, List<Case>>();
        for (Case c : newCases) {
            if (
                c.ContactId != null ||
                String.isBlank(c.SuppliedEmail) ||
                !MATCHED_ORIGINS.contains(c.Origin)
            ) {
                continue;
            }
            String email = c.SuppliedEmail.trim().toLowerCase();
            if (!casesByEmail.containsKey(email)) {
                casesByEmail.put(email, new List<Case>());
            }
            casesByEmail.get(email).add(c);
        }
        return casesByEmail;
    }

    private Map<String, List<Account>> findPersonAccounts(Set<String> emails) {
        Map<String, List<Account>> accountsByEmail = new Map<String, List<Account>>();
        for (Account a : [
            SELECT Id, PersonEmail, PersonContactId
            FROM Account
            WHERE IsPersonAccount = TRUE AND PersonEmail IN :emails
        ]) {
            String email = a.PersonEmail.toLowerCase();
            if (!accountsByEmail.containsKey(email)) {
                accountsByEmail.put(email, new List<Account>());
            }
            accountsByEmail.get(email).add(a);
        }
        return accountsByEmail;
    }

    private Map<String, Account> createMissingCustomers(
        Map<String, List<Case>> casesByEmail,
        Map<String, List<Account>> accountsByEmail
    ) {
        Map<String, Account> newAccountsByEmail = new Map<String, Account>();
        Id personRecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
            .get(PERSON_ACCOUNT_RECORD_TYPE)
            .getRecordTypeId();
        for (String email : casesByEmail.keySet()) {
            if (accountsByEmail.containsKey(email)) {
                continue;
            }
            Case firstCase = casesByEmail.get(email)[0];
            newAccountsByEmail.put(
                email,
                buildPersonAccount(firstCase, email, personRecordTypeId)
            );
        }
        if (newAccountsByEmail.isEmpty()) {
            return newAccountsByEmail;
        }

        insert as system newAccountsByEmail.values();

        Map<Id, Account> saved = new Map<Id, Account>(
            [
                SELECT Id, PersonContactId, PersonEmail
                FROM Account
                WHERE Id IN :newAccountsByEmail.values()
            ]
        );
        for (String email : newAccountsByEmail.keySet()) {
            newAccountsByEmail.put(
                email,
                saved.get(newAccountsByEmail.get(email).Id)
            );
        }
        return newAccountsByEmail;
    }

    @TestVisible
    private static Account buildPersonAccount(
        Case source,
        String email,
        Id recordTypeId
    ) {
        String fullName = String.isBlank(source.SuppliedName)
            ? ''
            : source.SuppliedName.normalizeSpace();
        String firstName = null;
        String lastName;
        if (String.isBlank(fullName)) {
            lastName = email.substringBefore('@');
        } else if (fullName.contains(' ')) {
            firstName = fullName.substringBeforeLast(' ');
            lastName = fullName.substringAfterLast(' ');
        } else {
            lastName = fullName;
        }
        return new Account(
            RecordTypeId = recordTypeId,
            FirstName = firstName == null
                ? null
                : firstName.left(MAX_NAME_LENGTH),
            LastName = lastName.left(MAX_LAST_NAME_LENGTH),
            PersonEmail = email,
            Phone = source.SuppliedPhone
        );
    }

    private void link(Case c, Account customer) {
        c.AccountId = customer.Id;
        c.ContactId = customer.PersonContactId;
    }
}
