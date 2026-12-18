import { createElement } from "lwc";
import CaseKnowledgeSuggestions from "c/caseKnowledgeSuggestions";
import { getRecord } from "lightning/uiRecordApi";
import { getNavigateCalledWith } from "lightning/navigation";
const ShowToastEventName = "lightning__showtoast";
import suggestArticles from "@salesforce/apex/CaseAssistController.suggestArticles";
import attachArticle from "@salesforce/apex/CaseAssistController.attachArticle";

jest.mock(
    "@salesforce/apex/CaseAssistController.suggestArticles",
    () => {
        const {
            createApexTestWireAdapter
        } = require("@salesforce/sfdx-lwc-jest");
        return { default: createApexTestWireAdapter(jest.fn()) };
    },
    { virtual: true }
);
jest.mock(
    "@salesforce/apex/CaseAssistController.attachArticle",
    () => ({ default: jest.fn() }),
    { virtual: true }
);

const ARTICLES = [
    {
        id: "ka0000000000001AAA",
        knowledgeArticleId: "kA0000000000001AAA",
        title: "Charged twice",
        summary: "Refund the duplicate.",
        sameCategory: true,
        attached: false
    },
    {
        id: "ka0000000000002AAA",
        knowledgeArticleId: "kA0000000000002AAA",
        title: "Invoice",
        summary: "Invoices are emailed.",
        sameCategory: false,
        attached: true
    }
];

// Waits for pending promises and re-rendering in tests
const flush = () =>
    new Promise((resolve) => {
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(resolve, 0);
    });

function createComponent() {
    const element = createElement("c-case-knowledge-suggestions", {
        is: CaseKnowledgeSuggestions
    });
    element.recordId = "500000000000001AAA";
    document.body.appendChild(element);
    return element;
}

describe("c-case-knowledge-suggestions", () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it("lists the suggested articles and marks attached ones", async () => {
        const element = createComponent();
        getRecord.emit({
            fields: { AI_Category__c: { value: "Billing and Payment" } }
        });
        suggestArticles.emit(ARTICLES);
        await flush();
        const root = element.shadowRoot;
        expect(root.querySelectorAll('[data-id="article"]').length).toBe(2);
        expect(root.querySelectorAll('[data-id="attach"]').length).toBe(1);
        expect(root.querySelectorAll('[data-id="attached"]').length).toBe(1);
        expect(suggestArticles.getLastConfig()).toEqual({
            caseId: "500000000000001AAA",
            aiCategory: "Billing and Payment"
        });
    });

    it("shows a message when nothing matches", async () => {
        const element = createComponent();
        suggestArticles.emit([]);
        await flush();
        expect(
            element.shadowRoot.querySelector('[data-id="empty"]')
        ).not.toBeNull();
    });

    it("opens an article", async () => {
        const element = createComponent();
        suggestArticles.emit(ARTICLES);
        await flush();
        element.shadowRoot.querySelector("a").click();
        const { pageReference } = getNavigateCalledWith();
        expect(pageReference.attributes.recordId).toBe("ka0000000000001AAA");
    });

    it("attaches an article", async () => {
        attachArticle.mockResolvedValue();
        const element = createComponent();
        const toastHandler = jest.fn();
        element.addEventListener(ShowToastEventName, toastHandler);
        suggestArticles.emit(ARTICLES);
        await flush();
        element.shadowRoot.querySelector('[data-id="attach"]').click();
        await flush();
        expect(attachArticle).toHaveBeenCalledWith({
            caseId: "500000000000001AAA",
            knowledgeArticleId: "kA0000000000001AAA"
        });
        expect(toastHandler.mock.calls[0][0].detail.variant).toBe("success");
    });

    it("shows an error toast when attaching fails", async () => {
        attachArticle.mockRejectedValue({
            body: { message: "Choose a valid knowledge article." }
        });
        const element = createComponent();
        const toastHandler = jest.fn();
        element.addEventListener(ShowToastEventName, toastHandler);
        suggestArticles.emit(ARTICLES);
        await flush();
        element.shadowRoot.querySelector('[data-id="attach"]').click();
        await flush();
        expect(toastHandler.mock.calls[0][0].detail.variant).toBe("error");
    });

    it("shows an error when suggestions can't be loaded", async () => {
        const element = createComponent();
        suggestArticles.error({ message: "boom" });
        await flush();
        expect(
            element.shadowRoot.querySelector('[data-id="error"]')
        ).not.toBeNull();
    });
});
