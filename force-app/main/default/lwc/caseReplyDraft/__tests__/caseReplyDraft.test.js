import { createElement } from "lwc";
import CaseReplyDraft from "c/caseReplyDraft";
import { getRecord, updateRecord } from "lightning/uiRecordApi";
const ShowToastEventName = "lightning__showtoast";
import generateReplyDraft from "@salesforce/apex/CaseAssistController.generateReplyDraft";

jest.mock(
    "@salesforce/apex/CaseAssistController.generateReplyDraft",
    () => ({ default: jest.fn() }),
    { virtual: true }
);

// Waits for pending promises and re-rendering in tests
const flush = () =>
    new Promise((resolve) => {
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(resolve, 0);
    });

function createComponent() {
    const element = createElement("c-case-reply-draft", { is: CaseReplyDraft });
    element.recordId = "500000000000001AAA";
    document.body.appendChild(element);
    return element;
}

describe("c-case-reply-draft", () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it("invites the agent to generate a reply when there is no draft", async () => {
        const element = createComponent();
        getRecord.emit({ fields: { AI_Reply_Draft__c: { value: null } } });
        await flush();
        expect(
            element.shadowRoot.querySelector('[data-id="empty"]')
        ).not.toBeNull();
        expect(
            element.shadowRoot.querySelector('[data-id="generate"]').label
        ).toBe("c.Case_Reply_Generate");
    });

    it("shows a saved draft with the send hint", async () => {
        const element = createComponent();
        getRecord.emit({
            fields: { AI_Reply_Draft__c: { value: "<p>Hi Anna</p>" } }
        });
        await flush();
        const root = element.shadowRoot;
        expect(root.querySelector('[data-id="editor"]').value).toBe(
            "<p>Hi Anna</p>"
        );
        expect(root.querySelector('[data-id="hint"]')).not.toBeNull();
        expect(root.querySelector('[data-id="generate"]').label).toBe(
            "c.Case_Reply_Regenerate"
        );
        expect(root.querySelector('[data-id="save"]').disabled).toBe(true);
    });

    it("generates a draft with AI", async () => {
        generateReplyDraft.mockResolvedValue("<p>Hi Anna, thanks.</p>");
        const element = createComponent();
        getRecord.emit({ fields: { AI_Reply_Draft__c: { value: null } } });
        await flush();
        element.shadowRoot.querySelector('[data-id="generate"]').click();
        await flush();
        expect(generateReplyDraft).toHaveBeenCalledWith({
            caseId: "500000000000001AAA"
        });
        expect(
            element.shadowRoot.querySelector('[data-id="editor"]').value
        ).toBe("<p>Hi Anna, thanks.</p>");
    });

    it("saves the agent's edits", async () => {
        const element = createComponent();
        const toastHandler = jest.fn();
        element.addEventListener(ShowToastEventName, toastHandler);
        getRecord.emit({
            fields: { AI_Reply_Draft__c: { value: "<p>Hi</p>" } }
        });
        await flush();
        const editor = element.shadowRoot.querySelector('[data-id="editor"]');
        editor.value = "<p>Hi Anna</p>";
        editor.dispatchEvent(new CustomEvent("change"));
        await flush();
        const save = element.shadowRoot.querySelector('[data-id="save"]');
        expect(save.disabled).toBe(false);
        save.click();
        await flush();
        expect(updateRecord).toHaveBeenCalledWith({
            fields: {
                Id: "500000000000001AAA",
                AI_Reply_Draft__c: "<p>Hi Anna</p>"
            }
        });
        expect(toastHandler.mock.calls[0][0].detail.variant).toBe("success");
    });

    it("shows an error toast when AI fails", async () => {
        generateReplyDraft.mockRejectedValue({
            body: { message: "AI is not available right now." }
        });
        const element = createComponent();
        const toastHandler = jest.fn();
        element.addEventListener(ShowToastEventName, toastHandler);
        getRecord.emit({ fields: { AI_Reply_Draft__c: { value: null } } });
        await flush();
        element.shadowRoot.querySelector('[data-id="generate"]').click();
        await flush();
        expect(toastHandler.mock.calls[0][0].detail.variant).toBe("error");
        expect(toastHandler.mock.calls[0][0].detail.message).toBe(
            "AI is not available right now."
        );
        expect(
            element.shadowRoot.querySelector('[data-id="empty"]')
        ).not.toBeNull();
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
