import { LightningElement, api, wire } from "lwc";
import {
    getRecord,
    getFieldValue,
    notifyRecordUpdateAvailable
} from "lightning/uiRecordApi";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import retriage from "@salesforce/apex/CaseAssistController.retriage";
import CATEGORY_FIELD from "@salesforce/schema/Case.AI_Category__c";
import SENTIMENT_FIELD from "@salesforce/schema/Case.AI_Sentiment__c";
import SUMMARY_FIELD from "@salesforce/schema/Case.AI_Summary__c";
import STATUS_FIELD from "@salesforce/schema/Case.AI_Triage_Status__c";
import TRIAGED_ON_FIELD from "@salesforce/schema/Case.AI_Triaged_On__c";
import ERROR_FIELD from "@salesforce/schema/Case.AI_Triage_Error__c";
import PRIORITY_FIELD from "@salesforce/schema/Case.Priority";
import TITLE from "@salesforce/label/c.Case_AI_Title";
import CATEGORY from "@salesforce/label/c.Case_AI_Category";
import SENTIMENT from "@salesforce/label/c.Case_AI_Sentiment";
import PRIORITY from "@salesforce/label/c.Case_AI_Priority";
import SUMMARY from "@salesforce/label/c.Case_AI_Summary";
import TRIAGED_ON from "@salesforce/label/c.Case_AI_Triaged_On";
import PENDING from "@salesforce/label/c.Case_AI_Pending";
import FAILED from "@salesforce/label/c.Case_AI_Failed";
import RERUN from "@salesforce/label/c.Case_AI_Rerun";
import RERUN_DONE from "@salesforce/label/c.Case_AI_Rerun_Done";
import ERROR_TITLE from "@salesforce/label/c.Case_Assist_Error_Title";

const FIELDS = [
    CATEGORY_FIELD,
    SENTIMENT_FIELD,
    SUMMARY_FIELD,
    STATUS_FIELD,
    TRIAGED_ON_FIELD,
    ERROR_FIELD,
    PRIORITY_FIELD
];
const SENTIMENT_CLASS = {
    Positive: "slds-theme_success",
    Neutral: "",
    Negative: "slds-theme_warning",
    "Very Negative": "slds-theme_error"
};
const PRIORITY_CLASS = {
    High: "slds-theme_error",
    Medium: "slds-theme_warning",
    Low: ""
};

/**
 * AI triage result for the case (NB3-15, uses NB3-13 triage).
 */
export default class CaseAiInsights extends LightningElement {
    @api recordId;

    labels = {
        TITLE,
        CATEGORY,
        SENTIMENT,
        PRIORITY,
        SUMMARY,
        TRIAGED_ON,
        PENDING,
        FAILED,
        RERUN,
        ERROR_TITLE
    };
    record;
    error;
    isRunning = false;

    @wire(getRecord, { recordId: "$recordId", fields: FIELDS })
    wiredRecord({ data, error }) {
        if (data) {
            this.record = data;
            this.error = undefined;
        } else if (error) {
            this.error = error.body ? error.body.message : error.message;
        }
    }

    value(field) {
        return this.record ? getFieldValue(this.record, field) : undefined;
    }

    get isLoading() {
        return !this.record && !this.error;
    }
    get category() {
        return this.value(CATEGORY_FIELD);
    }
    get sentiment() {
        return this.value(SENTIMENT_FIELD);
    }
    get priority() {
        return this.value(PRIORITY_FIELD);
    }
    get summary() {
        return this.value(SUMMARY_FIELD);
    }
    get triagedOn() {
        return this.value(TRIAGED_ON_FIELD);
    }
    get triageError() {
        return this.value(ERROR_FIELD);
    }
    get isPending() {
        return this.value(STATUS_FIELD) === "Pending";
    }
    get isFailed() {
        return this.value(STATUS_FIELD) === "Failed";
    }
    get hasResult() {
        return Boolean(this.record) && Boolean(this.category);
    }
    get sentimentClass() {
        return SENTIMENT_CLASS[this.sentiment] || "";
    }
    get priorityClass() {
        return PRIORITY_CLASS[this.priority] || "";
    }

    async handleRerun() {
        this.isRunning = true;
        try {
            await retriage({ caseId: this.recordId });
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            this.dispatchEvent(
                new ShowToastEvent({ title: RERUN_DONE, variant: "success" })
            );
        } catch (e) {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: ERROR_TITLE,
                    message: e.body ? e.body.message : e.message,
                    variant: "error"
                })
            );
        } finally {
            this.isRunning = false;
        }
    }
}
