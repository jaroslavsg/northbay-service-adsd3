import { LightningElement, api, wire } from "lwc";
import { NavigationMixin } from "lightning/navigation";
import { getRecord, getFieldValue } from "lightning/uiRecordApi";
import { refreshApex } from "@salesforce/apex";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import suggestArticles from "@salesforce/apex/CaseAssistController.suggestArticles";
import attachArticle from "@salesforce/apex/CaseAssistController.attachArticle";
import CATEGORY_FIELD from "@salesforce/schema/Case.AI_Category__c";
import TITLE from "@salesforce/label/c.Case_KB_Title";
import EMPTY from "@salesforce/label/c.Case_KB_Empty";
import ATTACH from "@salesforce/label/c.Case_KB_Attach";
import ATTACHED from "@salesforce/label/c.Case_KB_Attached";
import ATTACH_DONE from "@salesforce/label/c.Case_KB_Attach_Done";
import SAME_CATEGORY from "@salesforce/label/c.Case_KB_Same_Category";
import ERROR_TITLE from "@salesforce/label/c.Case_Assist_Error_Title";

/**
 * Suggested knowledge articles for the case (NB3-15).
 */
export default class CaseKnowledgeSuggestions extends NavigationMixin(
    LightningElement
) {
    @api recordId;

    labels = { TITLE, EMPTY, ATTACH, ATTACHED, SAME_CATEGORY, ERROR_TITLE };
    aiCategory;
    articles;
    error;
    wiredResult;

    @wire(getRecord, { recordId: "$recordId", fields: [CATEGORY_FIELD] })
    wiredCase({ data }) {
        if (data) {
            this.aiCategory = getFieldValue(data, CATEGORY_FIELD) || "";
        }
    }

    @wire(suggestArticles, { caseId: "$recordId", aiCategory: "$aiCategory" })
    wiredArticles(result) {
        this.wiredResult = result;
        if (result.data) {
            this.articles = result.data;
            this.error = undefined;
        } else if (result.error) {
            this.error = result.error.body
                ? result.error.body.message
                : result.error.message;
            this.articles = undefined;
        }
    }

    get isLoading() {
        return !this.articles && !this.error;
    }

    get isEmpty() {
        return Boolean(this.articles) && this.articles.length === 0;
    }

    handleOpen(event) {
        event.preventDefault();
        this[NavigationMixin.Navigate]({
            type: "standard__recordPage",
            attributes: {
                recordId: event.currentTarget.dataset.articleId,
                objectApiName: "Knowledge__kav",
                actionName: "view"
            }
        });
    }

    async handleAttach(event) {
        const knowledgeArticleId =
            event.currentTarget.dataset.knowledgeArticleId;
        try {
            await attachArticle({ caseId: this.recordId, knowledgeArticleId });
            await refreshApex(this.wiredResult);
            this.dispatchEvent(
                new ShowToastEvent({ title: ATTACH_DONE, variant: "success" })
            );
        } catch (e) {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: ERROR_TITLE,
                    message: e.body ? e.body.message : e.message,
                    variant: "error"
                })
            );
        }
    }
}
