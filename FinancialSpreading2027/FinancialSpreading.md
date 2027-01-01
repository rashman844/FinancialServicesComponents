# Financial Spreading – Build Notes

Org: `spreading` (admin@screening.labs.finspread) · API v68.0 (project and all metadata) · Source: `force-app/main/default`
Design source: `financial-spreading.zip` (LWC `financialSpreading` + `spreadData`), rebuilt as `rja_financialspreading` / `rja_spreaddata` and driven by org data.

## 1. Data model

All objects: Optional features all on (activities, bulk API, feeds, history, reports, search, sharing, streaming API, Chatter groups), reports enabled, sharing model Public Read/Write, Notes (`RelatedNoteList`) and Files related lists on the page layout, a tab, and a Lightning record page set as the org default View action.

| Object | API name | Record name | Page layout | Record page |
|---|---|---|---|---|
| Financial Report | `rja_finReports__c` | Fiscal Year (Text) | `rja_finreports_layout` | `rja_finreports_record_page` |
| Financial Spreading | `rja_finSpreading__c` | Spreading Reference (Auto Number `spr-{0000000000}`, start 1) | `rja_finspreading_layout` | `rja_finspreading_record_page` |
| Financial Spreading Calculation | `rja_finSpreadingCalc__c` | Fiscal Year (Text) | `rja_finspreadingcalc_layout` | `rja_finspreadingcalc_record_page` |

Record pages use the highlights panel, the record detail panel (which renders every field on the layout) and the related lists.

### Financial Report (`rja_finReports__c`) – inputs used by the calculations (USD millions, Currency 18,2)
`rja_account__c` (Lookup Account), `rja_sourcefileid__c` (Text 18, ContentDocument Id of the file the values came from, read-only on the layout), `rja_periodend__c` (Date), `rja_revenue__c`, `rja_cogs__c`, `rja_ebitda__c`, `rja_ebit__c`, `rja_net__c`, `rja_currentassets__c`, `rja_currentliabilities__c`, `rja_inventory__c`, `rja_cash__c`, `rja_receivables__c`, `rja_assets__c`, `rja_equity__c`, `rja_debt__c`, `rja_interest__c`, `rja_principal__c`, `rja_ocf__c`, `rja_capex__c`, `rja_avgassets__c`, `rja_avgequity__c`, `rja_avginventory__c`, `rja_avgreceivables__c`.

### Financial Spreading (`rja_finSpreading__c`)
`rja_account__c` (Lookup Account) plus, for each of Overall, Risk, Liquidity, Leverage, Profitability, Cash Flow and Operating Efficiency, a Long Text Area (131,000) and a restricted Picklist (Green, Amber, Gray, Red; default Gray):
- `rja_overallrecommendation__c` / `rja_overallindicator__c`
- `rja_risksummary__c` / `rja_riskindicator__c`
- `rja_liquiditysummary__c` / `rja_liquidityindicator__c`
- `rja_leveragesummary__c` / `rja_leverageindicator__c`
- `rja_profitabilitysummary__c` / `rja_profitabilityindicator__c`
- `rja_cashflowsummary__c` / `rja_cashflowindicator__c`
- `rja_operatingefficiencysummary__c` / `rja_operatingefficiencyindicator__c`

### Financial Spreading Calculation (`rja_finSpreadingCalc__c`)
- Lookups: `rja_account__c` (Account), `rja_finreport__c` (Financial Report), `rja_finspreading__c` (Financial Spreading)
- `rja_active__c` (Checkbox, default true) – only active records get a fiscal-year button
- `rja_revenue__c` (Currency, $M)
- Percent (value stored as 36.7 = 36.7%): `rja_grossmargin__c`, `rja_ebitdamargin__c`, `rja_operatingmargin__c`, `rja_netmargin__c`, `rja_roa__c`, `rja_roe__c`, `rja_workingcapitalrevenue__c`, `rja_debtassets__c`, `rja_ocfmargin__c`, `rja_fcfmargin__c`
- Number (2 dp): `rja_currentratio__c`, `rja_quickratio__c`, `rja_cashratio__c`, `rja_debtequity__c`, `rja_debtebitda__c`, `rja_interestcoverage__c`, `rja_dscr__c`, `rja_assetturnover__c`, `rja_inventoryturnover__c`, `rja_ocfdebt__c`
- Number (0 dp, days): `rja_dio__c`, `rja_dso__c`

Formulas (implemented in the trigger below): gross = (revenue − cogs)/revenue; ebitda margin = ebitda/revenue; operating = ebit/revenue; net = net/revenue; ROA = net/avgAssets; ROE = net/avgEquity; current = CA/CL; quick = (cash + receivables)/CL; cash ratio = cash/CL; NWC/revenue = (CA − CL)/revenue; D/E = debt/equity; D/A = debt/assets; debt/EBITDA; interest cover = ebit/interest; DSCR = ebitda/(interest + principal); asset turnover = revenue/avgAssets; inventory turnover = cogs/avgInventory; DIO = avgInventory/cogs×365; DSO = avgReceivables/revenue×365; OCF margin = ocf/revenue; FCF margin = (ocf − capex)/revenue; OCF/debt = ocf/debt.

## 2. Tabs
`rja_finReports__c`, `rja_finSpreading__c`, `rja_finSpreadingCalc__c` custom tabs (Money, Bridge, Box motifs). They are not added to any app navigation.

## 3. Permission sets
| Label | API name | Access |
|---|---|---|
| LabsRJAFSAdmin | `rja_labsrjafsadmin` | All three objects: create/read/edit/delete, view all and modify all records, view all fields; every field readable and editable; tabs visible; Apex class and Industry Average metadata access. **Assigned to `admin@screening.labs.finspread`.** |
| LabsRJAFSUser | `rja_labsrjafsuser` | All three objects: create, read, view all records; every field read-only; tabs visible; Apex class and Industry Average metadata access. No edit or delete. |

Note: because the user set grants Create but only read-only fields, a user can create a record with just its Name/auto number; they cannot populate other fields.

## 4. Industry averages (custom metadata)
Type `rja_industryavg__mdt` (field `rja_benchmark__c`, Number 12,4). One record per ratio, DeveloperName `rja_<ratioid>` (e.g. `rja_gross`, `rja_dscr`), holding the design's benchmark values (22 records). Edit them in Setup → Custom Metadata Types → Industry Average → Manage Records, or by deploying; no component change is needed.

## 5. Lightning Web Component
- `c-rja_financialspreading` (label "Financial Spreading", target: Account record page) and helper module `rja_spreaddata`.
- Apex: `rja_finspreadingcontroller.getSpreadData(accountId)` (cacheable, `with sharing`, `WITH USER_MODE`) returns active `rja_finSpreadingCalc__c` records for the Account (ordered by Name descending, with linked report inputs) and the benchmark map from `rja_industryavg__mdt`. Tests: `rja_finspreadingcontroller_test` (2 pass).
- Fiscal-year toggle buttons are built from the active calc records for the current account; the button label is the record Name. Toggling shows/hides that year's column.
- Key metric cards sit four across when the component is wide, two per row below about 46rem, and a single column below about 22rem (container queries on the component's own width, so it follows the record-page column, not the browser window). Dollar values are compact: $2.3M, $1.3B (billions), $1.2T, or $400K below one million (amounts are stored in USD millions).
- Metric cards (Total Revenue, EBITDA Margin, Current Ratio, DSCR) use the newest visible year and compare with the next older active record.
- Upload financial report (PDF/Excel/CSV) saves the file to Salesforce Files on the current Account. After the upload finishes, `rja_finspreadingcontroller.renameUploadedFiles` appends `_FinRep` to the file name before the extension (`file1.pdf` becomes `file1_FinRep.pdf`; Salesforce stores the title and extension separately, so the title gains the suffix). Files already ending in `_FinRep` are not renamed twice. The renamed name appears in the Source documents list and the Account's Files related list. If the rename fails, the file is still saved under its original name and the component says so. **Source documents** lists the `_FinRep` files the values were extracted from (file name, upload date, the fiscal years it supplied, and an Open file button that previews the file), not the Financial Report records. The link is the Financial Report field `rja_sourcefileid__c` (ContentDocument Id), set by the extractor; `rja_finspreadingcontroller.getSpreadData` returns the files (`SourceFile`: documentId, title, extension, uploaded, fiscalYears). Reports created by hand have no source file and are not listed. **Export CSV** downloads `<Account>_financial_spread.csv` (UTF-8 with BOM, built as a data URI so it downloads under Lightning Web Security). Contents: account name and the visible fiscal years, the key metric cards (label, value, trend), then the ratio matrix with columns Section, Financial ratio, Industry average and one column per visible fiscal year. Hidden years are not exported; nothing is exported when the account has no active calculations.
- **Languages (English / French):** every piece of component text is a Custom Label (`rja_*`, 94 labels in `labels/CustomLabels.labels-meta.xml`, imported in `lwc/rja_labels`) with French in `translations/fr.translation-meta.xml`. Rule: the user's **Salesforce language** controls the text (labels resolve per user). If the Salesforce language is English but the **browser language is French**, the component shows French (labels fetched with `rja_finspreadingcontroller.getLabels('fr', keys)`, which serves only `rja_` labels in `en_US`/`fr`) and uses the browser locale for number and date formats; otherwise numbers and dates follow the Salesforce locale (French: `1,06x`, `247,5Md`; English: `1.06x`, `$247.5B`). Ratio names, sections, units, trends, status messages, help text, the CSV headers and the admin notification are all translated. To add a label: add it to `CustomLabels`, add its French in `fr.translation-meta.xml`, and add the import and entry in `rja_labels.js`.
- **Accessibility:** the component is a labelled region with `lang` set to the active language; headings run h2 (component) > h3 (sections) > h4 (cards); each key-metric card is a group whose accessible name reads "label: value, trend"; fiscal-year buttons are native buttons with `aria-pressed` and a name ("Fiscal year 2025"); section toggles carry `aria-expanded` and a name that includes the ratio count; the upload button carries `aria-expanded`; the table has a caption, `scope` on every header and a keyboard-focusable scroll region; comparison badges are never colour-only (symbol plus hidden text "Above average"); decorative icons are hidden and the file icon has alternative text; status, error and "no data" messages use `role="status"`/`role="alert"` with `aria-live`; and `lightning-helptext` icons explain Key metrics, Financial ratios, Fiscal years, Source documents and Upload, with tooltips on Export and Upload. Colours come from SLDS themes so contrast follows the org theme (and the user's dark mode).
- **Styling:** SLDS first. The markup uses SLDS utility classes (`slds-card`, `slds-box`, `slds-grid`, `slds-media`, `slds-table`, `slds-badge`, `slds-theme_*`, `slds-text-*`, `slds-assistive-text`, `slds-scrollable_x`) and base components (`lightning-card`, `lightning-button`, `lightning-icon`, `lightning-file-upload`), so colours, spacing, typography and dark/branded themes come from the platform. Custom CSS is limited to a few rules in `rja_financialspreading.css`: the key-metric grid (container queries on the component's width, because SLDS grid breakpoints follow the viewport), the container declaration, tabular figures for numbers, and a 1rem spacer element between the key metrics and the Financial ratios panel (margins on `lightning-card` did not apply). Status colours use SLDS badge/text themes (success = above average, warning = below average); no hard-coded hex colours remain.
- Differences from the design: no hard-coded fixture, no Meridian sample label (account name is shown instead), and no app/home page targets.

## 5a. Automatic calculation (trigger)
- `rja_finreports_trigger` (after insert, after update on `rja_finReports__c`) calls `rja_finreportcalchandler.syncCalcs` (bulk-safe).
- **Step 1 – Financial Spreading:** for each report's Account it looks for an existing `rja_finSpreading__c`. If none exists, one is created (one per account per batch) before any calculation.
- **Step 2 – Calculation record:** it looks for an `rja_finSpreadingCalc__c` on the same Account whose Name equals the report's Name (case-insensitive). Found: it is updated. Not found: a new one is created with Active = true.
- Every calculation is stamped with the report link (`rja_finreport__c`), the Account, and the Financial Spreading link (set only when blank, so existing links are kept). An existing calculation keeps its Active flag.
- Ratios use the formulas in section 1 and are rounded to the stored scale (days to whole days). A blank input or zero divisor leaves that ratio blank and the component shows "—". Percent fields are written as 36.7 for 36.7%; `rja_revenue__c` is copied from the report.
- Renaming a report's fiscal year creates a new calculation under the new name; the old one is left in place.
- Tests: `rja_finreportcalchandler_test` (5 tests: insert, update without duplicate, blank inputs, spreading auto-created, existing calc matched by Name).

### How to use
1. Create a Financial Report: Name = fiscal year (e.g. `2025`), Account, and the input fields (USD millions). No need to create a Financial Spreading first.
2. Save. The Account gets a Financial Spreading (if it had none) and a Calculation named `2025`, ready to display. Edit the report any time to recalculate.
3. Untick Active on a calculation to remove its fiscal-year button and column from the component.
4. A report edit overwrites manual changes to the calculated fields.
5. Reports loaded in bulk (Data Loader, up to 200 per batch) go through the same trigger. `scripts/apex/rja_seed_sample.apex` inserts only the account, spreading record and reports; the trigger creates the calculations.

## 5b. Financial Report Extractor (prompt template + file trigger)
**Flow**
1. A PDF is uploaded with the component's upload button (or any file whose title contains `_FinRep`, saved to an Account). The component renames it to `name_FinRep.pdf`.
2. `rja_finrepfile_trigger` (after insert / after update on `ContentDocument`) fires when a file's title newly contains `_FinRep` and queues `rja_finreportextractor`. (Triggers cannot call the prompt directly, hence the queueable.)
3. The queueable confirms the file is a PDF, finds the Account it is linked to (`ContentDocumentLink`), then calls the Prompt Builder template **Financial Report Extractor** (`rja_financialreportextractor`, flex template, input `Input:rja_file` = the `ContentDocument` Id) through `rja_finreportpromptcaller`.
4. The prompt returns a JSON array with one object per fiscal year found in the file (the fiscal year separates the objects). Apex converts the printed units to USD millions (`unitMultiplier`), derives EBIT when no operating income line exists (profit before tax + interest expense − interest income) and EBITDA when it is not printed (EBIT + depreciation and amortisation, which the prompt searches for in the cash flow statement and notes), and averages opening and closing balances for the four average fields (closing balance alone if there is no comparative).
5. Each report is stamped with the file's Id (`rja_sourcefileid__c`). For each fiscal year Apex looks for a Financial Report on the same Account with Name = fiscal year: found, it is updated; not found, it is created with the fiscal year as its Name. Saving a report fires `rja_finreports_trigger` (section 5a), which creates or updates the Financial Spreading and calculation records.

**Components**
| Component | Purpose |
|---|---|
| `genAiPromptTemplates/rja_financialreportextractor` | Prompt template (label Financial Report Extractor, type flex, input File = ContentDocument, model `sfdc_ai__DefaultVertexAIGemini35Flash`) |
| `rja_finrepfile_trigger` | ContentDocument trigger |
| `rja_finreportextractor` | Queueable: account lookup, JSON parsing, create/update reports |
| `rja_finreportpromptservice` / `rja_finreportpromptcaller` | Interface and the `ConnectApi.EinsteinLLM` call, kept separate so everything else deploys without Einstein |
| `rja_finreportextractor_test` | 4 tests using a test seam in place of the prompt |

> **Read-only note: Financial Report token usage.** Financial Report Token (Extract Input: ~133K, Output: ~717). That is the approximate size of one extraction call to the Financial Report Extractor prompt (one annual report PDF). It is a reference figure, not a limit; actual usage varies with file length and content.

**Status in the `spreading` sandbox:** Einstein generative AI is enabled, the template `rja_financialreportextractor` and `rja_finreportpromptcaller` are deployed, and the flow was tested end to end with a two-year PDF (FY2022 and FY2021, in thousands): both fiscal years were extracted, two Financial Reports and two calculations were created, and the test data was then removed.

**Deploying to another org**
1. The org needs Einstein generative AI / Prompt Builder enabled, and the model in `primaryModel` (`sfdc_ai__DefaultVertexAIGemini35Flash`) available; change it in the template if not.
2. The project `sourceApiVersion` is 68.0 (the template properties `overridable`, `isCitationEnabled` and `templateFormat` are not valid below that).
3. The template carries `activeVersionIdentifier` / `versionIdentifier` so the version is active; without them the call fails with "No active template version". **Published versions are immutable:** editing the prompt text and redeploying with the same identifier changes nothing. To change the prompt, add a second `<templateVersions>` block (no `versionIdentifier`), deploy, retrieve the template to read the identifier Salesforce generated (`..._2`), set `activeVersionIdentifier` to it and deploy again. The template is currently on version 2 (adds `profitBeforeTax` and `interestIncome` and a fuller D&A search).
4. `sf project deploy start -o <org> -m GenAiPromptTemplate:rja_financialreportextractor -m ApexClass:rja_finreportpromptcaller`

**Failure alerts:** every failed extraction writes an Extraction Log row and sends the custom notification **Financial Report Extraction Failed** (`rja_extractionfailed`, bell and mobile push) to all active users with the System Administrator profile or the LabsRJAFSAdmin permission set; tapping it opens the log record. Title and body are the labels `rja_notif_title` and `rja_notif_body` (English default, French translation).

**Limits and notes**
- Only PDF files are processed. Re-uploading or renaming a file to add `_FinRep` re-runs extraction and overwrites the same fiscal years' values.
- Extracted values are written as the fiscal-year records' inputs; unreadable figures stay blank and the related ratios are blank.
- The queueable runs as the user whose upload triggered it; that user needs create/edit on Financial Reports (permission sets above) and access to the file.
- Model output can be wrong and can vary between runs on the same file (re-running the Glencore file moved EBITDA by several billion); review extracted reports before relying on the ratios.

## 6. Account record page
**Review of `rja_accountbusinessrecordpage` ("Business Account Record Page", Account, Desktop record home template)**
- Renamed from `rja_account_business_record_page` to the requested API name; the old page was deleted after both app assignments were switched.
- Header: highlights panel with dynamic actions: **Upload Financial Report** (`Account.rja_uploadfinancialreport`), Edit, Delete, Change Owner, Change Record Type (3 shown, the rest under the overflow menu). Dynamic actions replace the layout's action list on this page, so add any other action you need to the page's highlights panel in App Builder.
- Main region, in order: record detail panel (follows the page layout), Financial Spreading component (`c:rja_financialspreading`), related list container.
- Page layout `Account-Business Account Layout`: cloned from the existing `Account Layout` (no layout named "Business Account" existed), with Financial Spreadings and Financial Reports related lists added beside the existing Files list.
- Activation: Profile `Admin` + record type `Business_Account` → the layout above, and this page for profile Admin / record type Business Account in the **Sales** (`standard__LightningSales`) and **Risk Management** (`rja_riskmgmtapp`) apps (Salesforce requires an app for profile/record-type page assignment). Other apps need the same assignment in Lightning App Builder → Activation.
- Gaps noticed: the page has no tabs (everything is in one column), there is no Activity or Chatter component, and other profiles have no assignment, so they see their default Account page without the upload action or the component.

### 6b. Upload Financial Report (screen flow and page action)
- Flow `rja_uploadfinrep` (label **Upload Financial Report**, screen flow, **Active**) with input variable `recordId` (the Account).
  1. Screen: instructions and the file upload component (`forceContent:fileUpload`, PDF only, multiple files allowed, `recordId` = the Account so the files are saved to the account's Files). The output `contentVersionIds` is stored in `vFileIds`.
  2. Action: Apex `rja_finrepfilerename` appends `_FinRep` to each file's title before the extension (`file1.pdf` becomes `file1_FinRep.pdf`; same logic as the component upload). That update fires `rja_finrepfile_trigger`, which starts the Financial Report Extractor (section 5b).
  3. Confirmation screen; a fault path shows an error screen with the fault message.
- Quick action `Account.rja_uploadfinancialreport` (label Upload Financial Report, type Flow → `rja_uploadfinrep`), placed on the page's highlights panel as above.
- The action is also on `Account-Business Account Layout` in the Lightning Experience actions list (`platformActionList`: Upload Financial Report, Edit, Delete, Change Owner, Change Record Type). Flow actions cannot go in the layout's publisher `quickActionList`. Because this list did not exist before, the layout's Lightning actions are now exactly these five (previously the Salesforce defaults); add others in Setup → Page Layouts if needed. The record page's own dynamic action list (section 6) takes precedence on that page.
- Note: the file is saved as soon as it is chosen on the screen, but only renamed (and extracted) when **Upload** is pressed. If the user cancels after choosing a file, it stays on the account without `_FinRep` and is not extracted.
- Apex: `rja_finrepfilerename` (invocable) and `rja_finrepfilerename_test` (2 tests pass).

## 6a. Risk Management app
- Lightning **console** app, label Risk Management, API name `rja_riskmgmtapp` (Salesforce does not allow the `__c` suffix on app API names), file `applications/rja_riskmgmtapp.app-meta.xml`.
- Navigation tabs (each opens as a workspace tab): Accounts, Contacts, Cases, Financial Reports, Financial Spreadings.
- Visible to the System Administrator profile (`Admin.profile-meta.xml`, `applicationVisibilities`). Other profiles need the app assigned from Setup or a permission set.
- The Business Account record page `rja_accountbusinessrecordpage` (section 6) is also assigned to Admin / Business Account within this app.

## 7. Sample data
`scripts/apex/rja_seed_sample.apex` creates "Meridian Manufacturing (Sample)" (Business Account) with a Financial Spreading and FY2023–2025 reports from the design; the trigger generates the calculations. Already run once in the `spreading` sandbox.

## 8. Deploy / org
```sh
sf project deploy start -o spreading -d force-app
sf org assign permset -o spreading -n rja_labsrjafsadmin
sf apex run -o spreading -f scripts/apex/rja_seed_sample.apex   # optional sample data
```
Notes: the object list in the original request used `rja_financialspreadingcalc__c` in the LWC section; the real object is `rja_finSpreadingCalc__c`.
## 9. Calculation reference (read-only)

> **Read-only note.** This section is reference documentation of how values are calculated. It is generated from the code (`rja_finreportextractor`, `rja_finreportcalchandler`, `rja_spreaddata`) and is not an input: change the logic in Apex and then update this note, never the other way round. Amounts are USD millions unless stated.

### A. Extraction: file to Financial Report (`rja_finreportextractor`)
| Financial Report field | Rule |
|---|---|
| Name | Four-digit fiscal year of the period end (one report per year in the file) |
| All amounts | Printed value × `unitMultiplier` ÷ 1,000,000 (rounded to 2 dp) |
| `rja_cogs__c`, `rja_interest__c`, `rja_principal__c`, `rja_capex__c` | Absolute value (always positive) |
| EBIT (`rja_ebit__c`) | Printed operating income; if absent: profit before tax + interest expense − interest income; if still absent: EBITDA − D&A |
| EBITDA (`rja_ebitda__c`) | Printed EBITDA; if absent: EBIT + depreciation and amortisation |
| Average assets / equity / inventory / receivables | (opening balance + closing balance) ÷ 2 when the prior-year balance is printed; otherwise the closing balance |
| Anything not printed | Left blank (never invented) |

### B. Ratios: Financial Report to Financial Spreading Calculation (`rja_finreportcalchandler`)
A ratio is left blank if any input is blank or its divisor is 0. Ratios are rounded to 4 dp, percentages (×100) to 2 dp, days to whole days.

| Section | Calculation field | Formula |
|---|---|---|
| Key metric | `rja_revenue__c` | Revenue |
| Profitability | `rja_grossmargin__c` | (Revenue − COGS) ÷ Revenue × 100 |
| | `rja_ebitdamargin__c` | EBITDA ÷ Revenue × 100 |
| | `rja_operatingmargin__c` | EBIT ÷ Revenue × 100 |
| | `rja_netmargin__c` | Net income ÷ Revenue × 100 |
| | `rja_roa__c` | Net income ÷ Average assets × 100 |
| | `rja_roe__c` | Net income ÷ Average equity × 100 |
| Liquidity | `rja_currentratio__c` | Current assets ÷ Current liabilities |
| | `rja_quickratio__c` | (Cash + Receivables) ÷ Current liabilities |
| | `rja_cashratio__c` | Cash ÷ Current liabilities |
| | `rja_workingcapitalrevenue__c` | (Current assets − Current liabilities) ÷ Revenue × 100 |
| Leverage & coverage | `rja_debtequity__c` | Total debt ÷ Total equity |
| | `rja_debtassets__c` | Total debt ÷ Total assets × 100 |
| | `rja_debtebitda__c` | Total debt ÷ EBITDA |
| | `rja_interestcoverage__c` | EBIT ÷ Interest expense |
| | `rja_dscr__c` | EBITDA ÷ (Interest expense + Principal payments) |
| Operating efficiency | `rja_assetturnover__c` | Revenue ÷ Average assets |
| | `rja_inventoryturnover__c` | COGS ÷ Average inventory |
| | `rja_dio__c` | Average inventory ÷ COGS × 365 |
| | `rja_dso__c` | Average receivables ÷ Revenue × 365 |
| Cash flow | `rja_ocfmargin__c` | Operating cash flow ÷ Revenue × 100 |
| | `rja_fcfmargin__c` | (Operating cash flow − Capex) ÷ Revenue × 100 |
| | `rja_ocfdebt__c` | Operating cash flow ÷ Total debt |

### C. Display rules in the component (`rja_spreaddata`)
- Formats: `%` one decimal, `x` two decimals, `days` whole days, `$` one decimal followed by M.
- Industry average comparison (▲ above, = at, ▼ below) compares the **formatted** value with the formatted benchmark from `rja_industryavg__mdt`, so equal-looking values show "=".
- Metric cards use the newest visible fiscal year; the trend is against the next older active year: revenue as % change, percentages as percentage-point change (pp), ratios as absolute change (x).

## 10. Production readiness review

Reviewed against Salesforce well-architected guidance (trusted, easy, adaptable), Apex best practices and governor limits. Overall: **4.0 / 5 – ready for a controlled pilot; close the "Before GA" items below before wide release.**

### 10.1 Hardening applied in this review
| Area | Change |
|---|---|
| Data integrity | Validation rules on Financial Report and Calculation: `rja_accountrequired` (Account mandatory) and `rja_fiscalyearformat` (Name must be a 4-digit year, since matching, sorting and the extractor depend on it) |
| Duplicates | `rja_finreports_trigger` now also runs before insert/update: one Financial Report per Account + fiscal year, including duplicates inside one batch (`validateUnique`) |
| Trigger control | Custom permission `rja_bypasstriggers`, granted only by permission set **LabsRJAFSBypass** (`rja_labsrjafsbypass`) for data-load/integration users; deliberately not in LabsRJAFSAdmin |
| Sharing | `rja_finreportcalchandler` is `without sharing` on purpose (a user who cannot see an existing spreading/calculation must not cause a duplicate); documented in the class |
| Async limits | The extractor runs **one file per Queueable job** and chains the rest (each prompt call takes ~10 s and a transaction has a 120 s callout limit) |
| Observability | New object `rja_extractionlog__c` (Extraction Log): one row per file with status (Success/Failed), message, account, file Id and reports saved. Failures no longer only go to `System.debug` |
| Access | Permission sets now include the flow `rja_uploadfinrep`, the flow's Apex action `rja_finrepfilerename`, and the log object/fields |

### 10.2 Governor limits (per transaction)
| Entry point | SOQL | DML | Other | Notes |
|---|---|---|---|---|
| `rja_finreports_trigger` before | 1 | 0 | – | Same cost for 1 or 200 records |
| `rja_finreports_trigger` after | 3 | ≤2 (spreading insert, calculation upsert) | – | Bulk-safe: queries keyed by sets, no queries or DML in loops |
| `rja_finrepfile_trigger` (ContentDocument) | 0 | 0 | ≤1 enqueue | Title check only; negligible org-wide cost. 50-enqueue limit never approached |
| `rja_finreportextractor` job | 3 | 1 log + reports (≤2) + report-trigger cost (3 SOQL, ≤2 DML) | 1 prompt call | One file per job keeps callout time far from 120 s; chaining depth is one job per file |
| `getSpreadData` | 3 | 0 | – | `LIMIT 50` calculations; cacheable |
| `renameUploadedFiles` | 1 | 1 | – | Skips files already suffixed |
Heap and CPU are small (no large collections; PDF text is never held in Apex). Row limits: one account's calculations (tens of rows) are far below the 50,000 query row limit.

### 10.3 Scorecard
| Dimension | Score | Rationale |
|---|---|---|
| Apex: bulkification and limits | 4.5 | Set-based, constant query/DML count, async split per file |
| Security | 3.5 | `with sharing`, `WITH USER_MODE`, `stripInaccessible`, least-privilege permission sets, bypass isolated. Gaps: OWD is Public Read/Write (see below); `ContentDocument.Title` rename uses system DML after a user-mode access query; documents go to an LLM (Einstein Trust Layer applies, confirm data-residency/PII policy) |
| Data model | 3.5 | Clear objects, validation, duplicate control. Lookups (not master-detail) so no roll-ups or inherited sharing; field history enabled but no fields tracked; duplicates by concurrent inserts for the same account/year are still theoretically possible |
| Error handling and observability | 4 | Extraction Log, administrator notification, flow fault path, safe logging. No retry, no dashboard yet |
| Testing | 4 | 100% on controller, trigger and rename; 99% on the handler; 89% on the extractor (only the live Einstein call, `rja_finreportpromptcaller`, is uncovered). Assertions are behavioural (bulk, duplicates, failures, bypass). Gaps: no limited-user (`runAs`) permission tests, no LWC Jest tests |
| LWC / UX | 4.5 | SLDS-first, responsive by container width, accessible labels, no hard-coded colours, error and empty states. Text is in Custom Labels with French, accessible (section 5). Gaps: cacheable data can be stale until refresh, no Jest |
| AI extraction | 3 | Prompt versioned, deterministic JSON contract, derivations done in Apex, source file traceable. Gaps: model output varies run to run (observed), no balance-sheet reconciliation, no human review/approval state before calculations drive decisions |
| ALM and deployability | 4 | Source-controlled, one command deploys, docs complete. Gaps: no CI pipeline, scratch-org definition or unlocked package; prompt versions are immutable (procedure documented in 5b) |
| Documentation | 4.5 | This file: model, flow, calculations (section 9), deploy and enablement steps |
| **Overall** | **4.0** | |

### 10.4 Before GA (recommended)
1. **Sharing:** decide the data-access model. Financial and risk data at Public Read/Write is too open for most orgs: set OWD Private (or Controlled by Parent via master-detail to Account) and add sharing rules/role access; the handler is already `without sharing` so it keeps working.
2. **Human-in-the-loop for AI values:** add a Review Status on Financial Report (Extracted / Reviewed) and only mark calculations Active after review, or add reconciliation checks (assets = liabilities + equity, EBITDA ≥ EBIT) that flag the log row.
3. **Alerting (partly done):** administrators now receive a bell/mobile notification on every failure; still to add is a report and dashboard on `rja_extractionlog__c` (Failed in the last 7 days) and an email or Slack route for teams that do not use the bell.
4. **Prompt Builder access:** users who upload need Einstein prompt-template run access and the Einstein Generative AI licence; verify in a non-admin user test.
5. **Jest:** add Jest tests for `rja_spreaddata` formatting/trend logic (text is already in Custom Labels).
6. **ALM:** add a CI job (validate deploy + run tests) and a scratch-org definition. (All metadata is now API 68.)
7. **Field history:** track key report inputs (revenue, EBITDA, debt) since history is enabled but nothing is tracked.
8. **Limited-user tests:** `runAs` tests for LabsRJAFSUser (read-only fields, no edit/delete).

### 10.5 Operating notes
- Data loads: assign **LabsRJAFSBypass** to the load user; run calculations afterwards by re-saving the reports, or recalc through a one-off Apex script.
- Troubleshooting uploads: open the Extraction Log records (`rja_extractionlog__c`) for the file; "not linked to an Account" means the file was uploaded outside an Account.
- Re-running extraction: rename the file title without `_FinRep`, then add it back (the title change is what fires the trigger).

## 11. Packaging (second-generation)
- Package **Financial Spreading**: unlocked, no namespace, Id `0HogK0000006n65SAA`, created in the Dev Hub `devhub` (admin@screening.dow). Registered in `sfdx-project.json` (`packageDirectories[0].package`, `packageAliases`) with version `0.1.0.NEXT`; the package directory is `force-app`.
- **No package version has been built yet.** Build with `sf package version create -p "Financial Spreading" -v devhub -x -w 30 --code-coverage` (needs a `config/project-scratch-def.json` with the features the package needs, including Einstein generative AI for the prompt template, and `-x` can be replaced by an installation key).
- Known items to resolve before the first version builds or installs cleanly:
  1. `profiles/Admin.profile-meta.xml` and `applications/standard__LightningSales.app-meta.xml` modify standard metadata and are not packageable; move them to a separate non-packaged directory (for example `unpackaged/`) and deploy them after install.
  2. `rja_riskmgmtapp` and `Account-Business Account Layout` reference the org's `Account.Business_Account` record type, which the package does not contain; include the record type in the package or remove those references.
  3. Org-specific settings (Einstein enabled, translation workbench with French, Prompt Template access) are install prerequisites.
  4. Dev Hub package limits and the existing package `Financial Services Risk Rating` are unrelated and unchanged.
