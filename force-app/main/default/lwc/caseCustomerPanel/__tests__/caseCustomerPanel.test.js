import { createElement } from "lwc";
import CaseCustomerPanel from "c/caseCustomerPanel";
import getCustomerSnapshot from "@salesforce/apex/CaseAssistController.getCustomerSnapshot";
import { getNavigateCalledWith } from "lightning/navigation";

jest.mock(
    "@salesforce/apex/CaseAssistController.getCustomerSnapshot",
    () => {
        const {
            createApexTestWireAdapter
        } = require("@salesforce/sfdx-lwc-jest");
        return { default: createApexTestWireAdapter(jest.fn()) };
    },
    { virtual: true }
);

const SNAPSHOT = {
    accountId: "001000000000001AAA",
    name: "Anna Ozola",
    customerNumber: "C-1001",
    email: "anna@example.com",
    phone: "+371 20000000",
    isVip: true,
    openCases: 1,
    totalCases: 3,
    matchNeeded: false
};

const flush = () => Promise.resolve();

function createComponent() {
    const element = createElement("c-case-customer-panel", {
        is: CaseCustomerPanel
    });
    element.recordId = "500000000000001AAA";
    document.body.appendChild(element);
    return element;
}

describe("c-case-customer-panel", () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it("shows a spinner while loading", () => {
        const element = createComponent();
        expect(
            element.shadowRoot.querySelector("lightning-spinner")
        ).not.toBeNull();
    });

    it("shows the customer details, VIP badge and case counts", async () => {
        const element = createComponent();
        getCustomerSnapshot.emit(SNAPSHOT);
        await flush();
        const root = element.shadowRoot;
        expect(root.querySelector('[data-id="name"]').textContent).toBe(
            "Anna Ozola"
        );
        expect(root.querySelector('[data-id="vip"]')).not.toBeNull();
        expect(
            root.querySelector('[data-id="customer-number"]').textContent
        ).toBe("C-1001");
        expect(root.querySelector('[data-id="email"]').value).toBe(
            "anna@example.com"
        );
        expect(root.querySelector('[data-id="open-cases"]').textContent).toBe(
            "1"
        );
        expect(root.querySelector('[data-id="total-cases"]').textContent).toBe(
            "3"
        );
        expect(root.querySelector('[data-id="match-needed"]')).toBeNull();
    });

    it("hides the VIP badge for other customers", async () => {
        const element = createComponent();
        getCustomerSnapshot.emit({ ...SNAPSHOT, isVip: false });
        await flush();
        expect(element.shadowRoot.querySelector('[data-id="vip"]')).toBeNull();
    });

    it("opens the customer record", async () => {
        const element = createComponent();
        getCustomerSnapshot.emit(SNAPSHOT);
        await flush();
        element.shadowRoot.querySelector('[data-id="name"]').click();
        const { pageReference } = getNavigateCalledWith();
        expect(pageReference.attributes.recordId).toBe(SNAPSHOT.accountId);
        expect(pageReference.attributes.actionName).toBe("view");
    });

    it("asks the agent to choose the customer when several match", async () => {
        const element = createComponent();
        getCustomerSnapshot.emit({
            matchNeeded: true,
            openCases: 0,
            totalCases: 0
        });
        await flush();
        const root = element.shadowRoot;
        expect(root.querySelector('[data-id="match-needed"]')).not.toBeNull();
        expect(root.querySelector('[data-id="no-customer"]')).not.toBeNull();
        root.querySelector('[data-id="choose"]').click();
        const { pageReference } = getNavigateCalledWith();
        expect(pageReference.attributes.recordId).toBe("500000000000001AAA");
        expect(pageReference.attributes.actionName).toBe("edit");
    });

    it("shows an error when loading fails", async () => {
        const element = createComponent();
        getCustomerSnapshot.error({ message: "No access" });
        await flush();
        expect(
            element.shadowRoot.querySelector('[data-id="error"]').textContent
        ).toContain("No access");
    });
});
