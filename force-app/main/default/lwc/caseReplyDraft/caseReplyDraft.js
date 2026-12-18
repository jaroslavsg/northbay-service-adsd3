import { LightningElement, api, wire } from "lwc";
import {
    getRecord,
    getFieldValue,
    updateRecord,
    notifyRecordUpdateAvailable
} from "lightning/uiRecordApi";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import generateReplyDraft from "@salesforce/apex/CaseAssistController.generateReplyDraft";
import DRAFT_FIELD from "@salesforce/schema/Case.AI_Reply_Draft__c";
import ID_FIELD from "@salesforce/schema/Case.Id";
import TITLE from "@salesforce/label/c.Case_Reply_Title";
import GENERATE from "@salesforce/label/c.Case_Reply_Generate";
import REGENERATE from "@salesforce/label/c.Case_Reply_Regenerate";
import SAVE from "@salesforce/label/c.Case_Reply_Save";
import SAVED from "@salesforce/label/c.Case_Reply_Saved";
import EMPTY from "@salesforce/label/c.Case_Reply_Empty";
import HINT from "@salesforce/label/c.Case_Reply_Hint";
import ERROR_TITLE from "@salesforce/label/c.Case_Assist_Error_Title";

/**
 * AI reply draft for the case (NB3-15). Nothing is sent from this component.
 */
export default class CaseReplyDraft extends LightningElement {
    @api recordId;

    labels = { TITLE, SAVE, EMPTY, HINT, ERROR_TITLE };
    draft = "";
    savedDraft = "";
    isWorking = false;
    error;

    @wire(getRecord, { recordId: "$recordId", fields: [DRAFT_FIELD] })
    wiredRecord({ data, error }) {
        if (data) {
            this.savedDraft = getFieldValue(data, DRAFT_FIELD) || "";
            this.draft = this.savedDraft;
            this.error = undefined;
        } else if (error) {
            this.error = error.body ? error.body.message : error.message;
        }
    }

    get hasDraft() {
        return Boolean(this.draft);
    }

    get generateLabel() {
        return this.hasDraft ? REGENERATE : GENERATE;
    }

    get isSaveDisabled() {
        return this.isWorking || this.draft === this.savedDraft;
    }

    handleChange(event) {
        this.draft = event.target.value;
    }

    async handleGenerate() {
        this.isWorking = true;
        try {
            this.draft = await generateReplyDraft({ caseId: this.recordId });
            this.savedDraft = this.draft;
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
        } catch (e) {
            this.showError(e);
        } finally {
            this.isWorking = false;
        }
    }

    async handleSave() {
        this.isWorking = true;
        try {
            await updateRecord({
                fields: {
                    [ID_FIELD.fieldApiName]: this.recordId,
                    [DRAFT_FIELD.fieldApiName]: this.draft
                }
            });
            this.savedDraft = this.draft;
            this.dispatchEvent(
                new ShowToastEvent({ title: SAVED, variant: "success" })
            );
        } catch (e) {
            this.showError(e);
        } finally {
            this.isWorking = false;
        }
    }

    showError(e) {
        this.dispatchEvent(
            new ShowToastEvent({
                title: ERROR_TITLE,
                message: e.body ? e.body.message : e.message,
                variant: "error"
            })
        );
    }
}
