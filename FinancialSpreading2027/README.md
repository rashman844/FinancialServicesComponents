# Financial Spreading

A Salesforce package that turns uploaded annual-report PDFs into structured financial data and a ratio analysis on the Account record page.

A relationship manager or credit analyst uploads a company's financial statements to an Account. The package extracts the figures with a Prompt Builder template, calculates 22 standard financial ratios for each fiscal year, and shows them in a Lightning Web Component next to industry benchmarks.

For the full build notes, see [FinancialSpreading.md](FinancialSpreading.md). For end users and technical readers, see the two PDF guides in this folder.

## How it works

```
PDF upload ──► renamed to *_FinRep.pdf ──► ContentDocument trigger ──► Queueable extractor
                                                                              │
                                                  Prompt template (Einstein) ◄┘
                                                                              │
                              Financial Report (one per fiscal year, USD millions)
                                                                              │
                                                             Report trigger ──┤
                                                                              ▼
                          Financial Spreading (one per Account) + Calculation (one per fiscal year)
                                                                              │
                                                  Account page ◄── `rja_financialspreading` LWC
```

1. **Upload.** The user uploads a PDF from the component's upload button or the **Upload Financial Report** action (a screen flow). The file is saved to the Account's Files and `_FinRep` is appended to its name.
2. **Extract.** A `ContentDocument` trigger queues `rja_finreportextractor` (one file per job). It calls the **Financial Report Extractor** prompt template, which returns one JSON object per fiscal year found. Apex converts units to USD millions, derives EBIT and EBITDA when they aren't printed, and averages opening and closing balances.
3. **Store.** Each fiscal year becomes a **Financial Report** record (updated if one already exists for that Account and year). Each extraction also writes an **Extraction Log** row. Failures notify administrators.
4. **Calculate.** A Financial Report trigger creates the **Financial Spreading** for the Account if it's missing, and creates or updates a **Financial Spreading Calculation** for the fiscal year with the ratios.
5. **Display.** The component shows fiscal-year toggles, key metric cards with trends, a ratio matrix compared with industry averages, source documents and a CSV export.

## What's included

| Area | Contents |
|---|---|
| Objects | Financial Report (`rja_finReports__c`), Financial Spreading (`rja_finSpreading__c`), Financial Spreading Calculation (`rja_finSpreadingCalc__c`), Extraction Log (`rja_extractionlog__c`), Industry Average custom metadata (`rja_industryavg__mdt`, 22 benchmark records) |
| UI | LWC `rja_financialspreading` (English and French, accessible, SLDS), Account record page `rja_accountbusinessrecordpage`, record pages and layouts for each object, tabs, Risk Management console app |
| Automation | Triggers on Financial Report and ContentDocument, queueable extractor, calculation handler, screen flow `rja_uploadfinrep`, Account quick action, failure notification |
| AI | Prompt Builder template `rja_financialreportextractor`, called through `rja_finreportpromptcaller` |
| Security | Permission sets `rja_labsrjafsadmin`, `rja_labsrjafsuser` (read-only) and `rja_labsrjafsbypass` (skips triggers for data loads), plus custom permission `rja_bypasstriggers` |
| Tests | Apex tests for the controller, calculation handler, extractor and file rename |

## Ratios calculated

Each fiscal year gets these ratios, which are left blank when an input is missing or the divisor is zero:

- **Profitability:** gross, EBITDA, operating and net margin, ROA, ROE
- **Liquidity:** current, quick and cash ratio, working capital as a percentage of revenue
- **Leverage and coverage:** debt/equity, debt/assets, debt/EBITDA, interest coverage, DSCR
- **Operating efficiency:** asset turnover, inventory turnover, days inventory (DIO), days sales outstanding (DSO)
- **Cash flow:** operating cash flow margin, free cash flow margin, operating cash flow/debt

The exact formulas are in section 9 of [FinancialSpreading.md](FinancialSpreading.md). Industry benchmarks can be edited under Setup → Custom Metadata Types → Industry Average without changing any code.

## Prerequisites

- Salesforce CLI and a Dev Hub or target org
- Einstein generative AI and Prompt Builder enabled, with the model named in the template (`sfdc_ai__DefaultVertexAIGemini35Flash`) available. Change it in the template if it isn't.
- Translation Workbench enabled with French, if you want the French text
- Source API version 68.0 (set in `sfdx-project.json`)
- The Account record type `Business_Account`, which the Account page, layout and Risk Management app reference

## Deploy

```bash
sf project deploy start -o <org-alias> -d force-app
sf org assign permset -o <org-alias> -n rja_labsrjafsadmin
```

The package is an unlocked, no-namespace second-generation package named **Financial Spreading**, registered in `sfdx-project.json`. No package version has been built yet.

## Using it

1. Open a Business Account and choose **Upload Financial Report**, or use the upload button in the Financial Spreading component. Only PDFs are processed.
2. Wait for extraction to finish. Each fiscal year in the file appears as a button on the component.
3. Review the extracted Financial Report values. The model's output can vary between runs, so check the figures before relying on the ratios.
4. To hide a year, untick **Active** on its calculation record. To re-run extraction, remove `_FinRep` from the file title and add it back.
5. If something fails, open the Extraction Log records for the file. Administrators also get a bell notification.

You can also create Financial Reports by hand, or load them in bulk with Data Loader. The trigger creates the spreading and calculation records in either case.

## Before wider release

These are the main open items from the production readiness review (section 10 of the build notes):

- The objects use a Public Read/Write sharing model, which is too open for most orgs.
- There is no human review step before AI-extracted values drive the calculations.
- There are no LWC Jest tests and no `runAs` permission tests.
- There is no CI pipeline yet.
