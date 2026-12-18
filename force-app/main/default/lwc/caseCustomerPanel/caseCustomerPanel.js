import { LightningElement, api, wire } from "lwc";
import { NavigationMixin } from "lightning/navigation";
import getCustomerSnapshot from "@salesforce/apex/CaseAssistController.getCustomerSnapshot";
import TITLE from "@salesforce/label/c.Case_Customer_Title";
import NONE from "@salesforce/label/c.Case_Customer_None";
import MATCH_NEEDED from "@salesforce/label/c.Case_Customer_Match_Needed";
import CHOOSE from "@salesforce/label/c.Case_Customer_Choose";
import VIP from "@salesforce/label/c.Case_Customer_Vip";
import CUSTOMER_NUMBER from "@salesforce/label/c.Case_Customer_Number";
import EMAIL from "@salesforce/label/c.Case_Customer_Email";
import PHONE from "@salesforce/label/c.Case_Customer_Phone";
import OPEN_CASES from "@salesforce/label/c.Case_Customer_Open_Cases";
import TOTAL_CASES from "@salesforce/label/c.Case_Customer_Total_Cases";
import ERROR_TITLE from "@salesforce/label/c.Case_Assist_Error_Title";

/**
 * Shows the customer of the case (NB3-15).
 */
export default class CaseCustomerPanel extends NavigationMixin(
    LightningElement
) {
    @api recordId;

    labels = {
        TITLE,
        NONE,
        MATCH_NEEDED,
        CHOOSE,
        VIP,
        CUSTOMER_NUMBER,
        EMAIL,
        PHONE,
        OPEN_CASES,
        TOTAL_CASES,
        ERROR_TITLE
    };
    snapshot;
    error;

    @wire(getCustomerSnapshot, { caseId: "$recordId" })
    wiredSnapshot({ data, error }) {
        if (data) {
            this.snapshot = data;
            this.error = undefined;
        } else if (error) {
            this.error = error.body ? error.body.message : error.message;
            this.snapshot = undefined;
        }
    }

    get isLoading() {
        return !this.snapshot && !this.error;
    }

    get hasCustomer() {
        return Boolean(this.snapshot && this.snapshot.accountId);
    }

    get showNoCustomer() {
        return Boolean(this.snapshot && !this.snapshot.accountId);
    }

    get matchNeeded() {
        return Boolean(this.snapshot && this.snapshot.matchNeeded);
    }

    handleOpenCustomer(event) {
        event.preventDefault();
        this[NavigationMixin.Navigate]({
            type: "standard__recordPage",
            attributes: {
                recordId: this.snapshot.accountId,
                actionName: "view"
            }
        });
    }

    handleChooseCustomer() {
        this[NavigationMixin.Navigate]({
            type: "standard__recordPage",
            attributes: {
                recordId: this.recordId,
                objectApiName: "Case",
                actionName: "edit"
            }
        });
    }
}
