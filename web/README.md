# Web contact form

`northbay-contact-form.html` is the Web-to-Case form for the Northbay website (NB3-12).

| Placeholder      | Replace with                                                                                                                                                                          |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `__ORG_ID__`     | The 15- or 18-character ID of the Salesforce org that should receive the cases (Setup > Company Information > Salesforce.com Organization ID). Development org: `00DQy000013ZZenMAG`. |
| `__RETURN_URL__` | The website page shown after the form is sent, for example a thank-you page.                                                                                                          |

Fields sent: name, email, phone, subject, description. Salesforce sets Origin to Web (Web-to-Case settings). Customer matching links the case to the Person Account with the same email, creates a new Person Account if there is none, or flags the case when several customers share the email.

Web-to-Case allows up to 5,000 cases per 24 hours.
