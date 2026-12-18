# Project notes

Northbay customer service org. Customers are individuals and are stored as Person Accounts. Requests come in by email and through the web form and are worked as Cases by the service team. The company guideline in [guideline.md](guideline.md) applies; this page lists what is specific to this project.

## Naming

| What | Pattern | In this org |
| --- | --- | --- |
| Custom object | Business noun, singular, words joined with underscores | None yet: the org uses standard objects only |
| Custom field | Business name, words joined with underscores | `Case.Resolution_Code__c`, `Case.First_Response_Due__c` |
| Person account field | Created on Contact, used on the person account with `__pc` | `VIP__c` → `Account.VIP__pc` |
| Load key field | Name of the key in the old helpdesk, External ID + Unique | `Account.Customer_Number__c`, `Case.Legacy_Case_Number__c` |
| Validation rule | What it enforces | `Resolution_Code_Required` |
| Flow | `Object_Action_Detail`, label `Object - Action Detail` | `Case_Set_VIP_Priority`, `Case_Close_Guided` |
| Apex trigger / handler / test | `ObjectTrigger`, `ObjectTriggerHandler`, `ClassTest` | `CaseTrigger`, `CaseTriggerHandler`, `CaseTriggerHandlerTest` |
| Permission set | Role | `Service_Agent` |
| Custom permission | What it allows | `Bypass_Case_Automation` |
| Queue | Team name | `General`, `Complaints` |
| Email template | Event, in the Northbay Service folder | `Case Closed` |

## Trigger framework

- One trigger per object. The trigger holds no logic: it calls the object's handler class.
- The handler has one public method per trigger event (`beforeInsert`, `afterUpdate`, ...) and private methods for each piece of logic.
- Add new logic to the existing handler. Simple field updates on the same record go into a before-save Flow instead of Apex.

## Test rules

- One test class per Apex class, named `<Class>Test`.
- Tests create their own data. No `SeeAllData=true`, no hard-coded record IDs.
- Assert on outcomes (field values, records created), not only that the code ran.
- Include a bulk test with more than 200 records for trigger logic.
- Coverage at least 85% for every class. Run all local tests before each deploy.

## Solution overview

- **Intake.** Cases are created by Email-to-Case (routing address "Northbay Service") and Web-to-Case (form in `web/`). The active case assignment rule `Standard` puts every new case into the General queue. `CaseCustomerMatchService` (called from `CaseTriggerHandler`) links email and web cases to the Person Account with the sender's email, creates a new Person Account when there is none, and checks Customer Match Needed when several customers share the email (NB3-12).
- **AI triage.** Every new case gets AI Triage Status Pending; `CaseTriageQueueable` jobs (10 cases each, started from `CaseTriggerHandler.afterInsert`) call the Prompt Builder template `Case_Triage` through `AiGateway` / `PromptTemplateGateway` and `CaseTriageService` saves AI Category (global value set `Service_Category`), AI Sentiment, AI Summary and Priority. VIP cases stay High; First Response Due is recalculated from the created time when Priority changes; cases owned by General move to Complaints when the category is Complaint, the sentiment is Very Negative, or Negative with High priority. Errors are kept in AI Triage Error (list view "AI triage failed") (NB3-13).
- **VIP customers.** Customers are flagged VIP on the person account. The before-save Flow `Case_Set_VIP_Priority` sets Priority to High when a case is created for a VIP customer.
- **First response.** `CaseTrigger` sets First Response Due when a case is created: High priority 4 hours, Medium 8 hours, Low 24 hours.
- **Knowledge.** Lightning Knowledge with record types FAQ (default) and How To, fields Answer, Category (global value set `Service_Category`, same as AI Category on Case), Source Case and AI Generated on the Knowledge layout. Agents read articles through `Service_Agent`; the team lead writes and publishes with `Knowledge_Manager` and the Knowledge User flag. Starter articles: `scripts/seed-knowledge.sh` (NB3-14).
- **Closing.** A case can't be closed without a Resolution Code. Agents close cases with the action Close Case (Guided), which starts the Screen Flow `Case_Close_Guided`: Resolution Code and Resolution Notes, whether an attached article solved the case, optional capture of a Draft FAQ article written by AI (`KnowledgeDraftService`, prompt template `Knowledge_Article_Draft`), then Status Closed and the Case Closed email. The standard close and email actions still work (NB3-16).
- **Case screen.** The team works cases in Lightning Experience on the record page `Case_Record_Page` (header and three columns): the customer panel (`caseCustomerPanel`) on the left; highlights, feed, details (Case page layout) and related lists in the centre; AI insights (`caseAiInsights`), suggested articles (`caseKnowledgeSuggestions`) and the AI reply draft (`caseReplyDraft`) on the right. The components use `CaseAssistController`, `KnowledgeSuggestionService` and the prompt template `Case_Reply_Draft`; all text shown comes from Custom Labels. The action Reply with AI Draft opens the email composer; `CaseEmailDefaultsHandler` (Email Action default handler in Support Settings) puts the draft into the body. Nothing is sent without the agent (NB3-15).
- **Access.** Service users have the Standard User profile and get Case and Account access from the `Service_Agent` permission set. They are members of both queues. The custom permission `Bypass_Case_Automation` lets data load users skip the phase 2 case automation.
- **History.** Customers and their closed cases were moved over from the old helpdesk; `Customer_Number__c` and `Legacy_Case_Number__c` keep the old keys. See the README for loading them into a new org.
