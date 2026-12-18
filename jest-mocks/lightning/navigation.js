/**
 * Jest mock for lightning/navigation that records the last navigation, so
 * tests can check where a component navigates.
 */
export const CurrentPageReference = jest.fn();

let navigatePageReference;
let navigateReplace;

const Navigate = Symbol("Navigate");
const GenerateUrl = Symbol("GenerateUrl");
export const NavigationMixin = (Base) => {
  return class extends Base {
    [Navigate](pageReference, replace) {
      navigatePageReference = pageReference;
      navigateReplace = replace;
    }
    [GenerateUrl]() {
      return Promise.resolve("https://www.example.com");
    }
  };
};
NavigationMixin.Navigate = Navigate;
NavigationMixin.GenerateUrl = GenerateUrl;

/**
 * @returns the page reference and replace flag of the last navigation
 */
export const getNavigateCalledWith = () => ({
  pageReference: navigatePageReference,
  replace: navigateReplace
});
