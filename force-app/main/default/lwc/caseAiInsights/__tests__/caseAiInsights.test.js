import { createElement } from "lwc";
import CaseAiInsights from "c/caseAiInsights";
import { getRecord, notifyRecordUpdateAvailable } from "lightning/uiRecordApi";
const ShowToastEventName = "lightning__showtoast";
import retriage from "@salesforce/apex/CaseAssistController.retriage";

jest.mock(
    "@salesforce/apex/CaseAssistController.retriage",
    () => ({ default: jest.fn() }),
    { virtual: true }
);

function record(values) {
    const fields = {};
    Object.keys(values).forEach((k) => {
        fields[k] = { value: values[k] };
    });
    return { fields };
}

const COMPLETED = record({
    AI_Category__c: "Billing and Payment",
    AI_Sentiment__c: "Very Negative",
    AI_Summary__c: "Charged twice for order NB1.",
    AI_Triage_Status__c: "Completed",
    AI_Triaged_On__c: "2026-12-18T15:00:00.000Z",
    AI_Triage_Error__c: null,
    Priority: "High"
});

// Waits for pending promises and re-rendering in tests
const flush = () =>
    new Promise((resolve) => {
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(resolve, 0);
    });

function createComponent() {
    const element = createElement("c-case-ai-insights", { is: CaseAiInsights });
    element.recordId = "500000000000001AAA";
    document.body.appendChild(element);
    return element;
}

describe("c-case-ai-insights", () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it("shows category, sentiment, priority and summary", async () => {
        const element = createComponent();
        getRecord.emit(COMPLETED);
        await flush();
        const root = element.shadowRoot;
        expect(root.querySelector('[data-id="category"]').label).toBe(
            "Billing and Payment"
        );
        expect(root.querySelector('[data-id="sentiment"]').label).toBe(
            "Very Negative"
        );
        expect(root.querySelector('[data-id="sentiment"]').className).toContain(
            "slds-theme_error"
        );
        expect(root.querySelector('[data-id="priority"]').label).toBe("High");
        expect(root.querySelector('[data-id="summary"]').textContent).toBe(
            "Charged twice for order NB1."
        );
    });

    it("shows a pending message while AI is working", async () => {
        const element = createComponent();
        getRecord.emit(record({ AI_Triage_Status__c: "Pending" }));
        await flush();
        expect(
            element.shadowRoot.querySelector('[data-id="pending"]')
        ).not.toBeNull();
        expect(
            element.shadowRoot.querySelector('[data-id="category"]')
        ).toBeNull();
    });

    it("shows the error when triage failed", async () => {
        const element = createComponent();
        getRecord.emit(
            record({
                AI_Triage_Status__c: "Failed",
                AI_Triage_Error__c: "AI service error"
            })
        );
        await flush();
        expect(
            element.shadowRoot.querySelector('[data-id="failed"]').textContent
        ).toContain("AI service error");
    });

    it("re-runs AI and refreshes the record", async () => {
        retriage.mockResolvedValue();
        const element = createComponent();
        const toastHandler = jest.fn();
        element.addEventListener(ShowToastEventName, toastHandler);
        getRecord.emit(COMPLETED);
        await flush();
        element.shadowRoot.querySelector('[data-id="rerun"]').click();
        await flush();
        expect(retriage).toHaveBeenCalledWith({ caseId: "500000000000001AAA" });
        expect(notifyRecordUpdateAvailable).toHaveBeenCalledWith([
            { recordId: "500000000000001AAA" }
        ]);
        expect(toastHandler.mock.calls[0][0].detail.variant).toBe("success");
    });

    it("shows an error toast when re-run fails", async () => {
        retriage.mockRejectedValue({
            body: { message: "AI is not available" }
        });
        const element = createComponent();
        const toastHandler = jest.fn();
        element.addEventListener(ShowToastEventName, toastHandler);
        getRecord.emit(COMPLETED);
        await flush();
        element.shadowRoot.querySelector('[data-id="rerun"]').click();
        await flush();
        expect(toastHandler.mock.calls[0][0].detail.variant).toBe("error");
        expect(toastHandler.mock.calls[0][0].detail.message).toBe(
            "AI is not available"
        );
    });

    it("shows an error when the record can't be loaded", async () => {
        const element = createComponent();
        getRecord.error({ message: "No access" });
        await flush();
        expect(
            element.shadowRoot.querySelector('[data-id="error"]')
        ).not.toBeNull();
    });
});
