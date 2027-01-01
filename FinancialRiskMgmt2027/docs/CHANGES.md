# Change log: Financial Risk Rating

## 1. PartyProfile fields (all with field history tracking, API names prefixed `rja_`)

| Field | API name | Type | Default |
|---|---|---|---|
| Risk Rating | `rja_riskrating__c` | Picklist: -, Low, Low/Med, Medium, Med/High, High | - |
| Risk Impact | `rja_riskimpact__c` | Picklist: -, Low, Low/Med, Medium, Med/High, High | - |
| Risk Likelihood | `rja_risklikelihood__c` | Picklist: -, Frequent, Likely, Possible, Unlikely, Rare | - |
| AI Risk Summary | `rja_airisksummary__c` | Long Text Area (131000) | |

Field history tracking is also enabled on the PartyProfile object (`PartyProfile.object-meta.xml`).

## 2. Business Rules Engine: decision matrix

- **Financial Risk Rating Matrix**, unique name `rja_finriskratingmatrix`, columns Impact, Likelihood (inputs) and Rating (output), 26 rows.
- Loaded with `scripts/apex/loadFinRiskRatingMatrix.apex`, which is idempotent.
- The brief had *High, Rare, Low, Low/Med* on row 21; this was taken as **High, Rare, Low/Med** (this also matches the design file).
- Note that no combination in the matrix produces **Medium**, so it is a valid picklist value but only appears if set by hand.

## 3. Permission set: LabRJARiskRating (`rja_labrjariskrating`)

- PartyProfile object: read, create, edit.
- The four new fields: read and edit.
- Apex classes: `RJA_PartyProfileTriggerHandler`, `RJA_RiskAssessmentController`, `RJA_RiskRatingService`.
- Flow access: `rja_setriskrating`.
- Assigned to `admin@screening.labs.riskmgmt`.
- Apex trigger: `RJA_PartyProfileTrigger` (triggers have no permission entry; they run for everyone).

## 4. Apex

| Class | Notes |
|---|---|
| `RJA_PartyProfileTrigger` | before insert, before update; delegates to the handler |
| `RJA_PartyProfileTriggerHandler` | recalculates only when Impact or Likelihood is new or changed |
| `RJA_RiskRatingService` | one query for the whole matrix, cached; falls back to a built-in copy; no SOQL in loops |
| `RJA_RiskAssessmentController` | `getAssessment`, `getRatingMatrix` (cacheable), `saveAssessment`; user mode SOQL/DML |
| Tests | `RJA_RiskRatingServiceTest`, `RJA_PartyProfileTriggerTest`, `RJA_RiskAssessmentControllerTest`, `RJA_TestDataFactory`: 25 tests, 100% coverage of every class |

## 5. Lightning web component `rjaRiskAssessment`

- Built from the supplied design (`riskAssessment`): inputs, rating pill, heat map and legend.
- *Risk Severity* in the design is called **Risk Impact**.
- Likelihood, Impact and Rating use the Party Profile picklist values; the heat map is drawn from the decision matrix via Apex.
- **Set Rating** saves the values to the Party Profile; the trigger sets the rating, which is read back and displayed.
- The design's "recommended / override / revert" panel and sample summary were removed, since values now come from the record.
- New property `showAiSummary` (default off) shows or hides the AI Risk Summary.
- Styled with SLDS 2 styling hooks; accessible markup (labels, live region, table caption).
- Jest tests in `__tests__` (31 tests, 100% line coverage).

## 6. Flow `rja_setriskrating` ("Set Risk Rating")

- Variables (Text, input): `recordId`, `partyprofileId`.
- Looks up the Party Profile where `AccountId = recordId`; if found sets `partyprofileId`, otherwise creates one (AccountId = recordId, Name = Account name) and looks it up again.
- Screen: Risk Likelihood and Risk Impact pick lists inline with the Risk Rating (read only), and two reference tables below (Likelihood left, Impact right).
- On Finish, updates Risk Likelihood and Risk Impact on the Party Profile; the trigger sets the rating.
- The Risk Rating shown on the screen is the value from when the screen opened; it refreshes the next time the flow is opened.
- In the Impact table the source image's header labels sit one column off from the content, so the columns are labelled *Financial*, *Client*, *Legal & Regulatory* and *Reputational*. Edit the Display Text to change them.
- Quick action `Account.rja_Set_Risk_Rating` launches the flow.

## 7. Packaging and docs

- Unlocked 2GP package **RJA Financial Risk Rating** (`0HogK0000006s5lSAA`), first version 1.0.0-1 (`04tgK000000mT4XQAU`), created with `--skip-validation`; see section 8 for later versions.
- `README.md`: components, dependencies and deployment.
- `package.json`, `jest.config.js`: LWC unit test tooling.

## 8. Review follow-up

- **Editable rating with history.** Users can edit `rja_riskrating__c`. The trigger recalculates only when Impact/Likelihood change *and* the rating was not changed in the same save. New `RJA_RiskHistoryService` reads the field history (`PartyProfileHistory`) and the component shows a banner: who changed it, when, the original and new values, and a **Revert to original values** button (`revertLastChange`; old values come from history on the server).
- **Flow**: `Get Party Profile` now sorts by `CreatedDate` ascending, matching Apex (oldest profile wins). Duplicate profiles are not blocked, because other processes may legitimately create them; both paths pick the same one.
- **AI summary**: `RJA_AiSummaryService` runs prompt template `rja_riskmgmtaIsummary` (*Risk Management AI Summary*, flex, input = Account) and falls back to a labelled mock result. The template (`prompt-templates/`) is a placeholder returning a mock result. `getAssessment` only returns the summary when the component's *Show AI summary* setting is on; **Generate summary** button added.
- **SLDS 2**: Set Rating / Revert / Generate use `lightning-button`; notices use SLDS scoped-notification blueprints; hard-coded sizes replaced by styling hooks; unsupported hook removed. The SLDS linter reports no violations (was 14 warnings).
- **LWC fixes**: spinner no longer spins without a record; load and action errors are shown separately; a failed cache refresh after a successful save is no longer reported as a save error; the heat map waits for the matrix instead of showing blanks.
- **Hardening**: warning banner when the default matrix is in use; record-type visibility rule removed from the page; Account view override moved to `activation/` (not packaged); `RJA_AiSummaryService`, `RJA_RiskHistoryService` added to the permission set.
- **Tests**: 47 Apex tests and 31 Jest tests (see the final bullet for the history behaviour that changed the tests).
- **Packaging**: version 1.0.0-3 (`04tgK000000mblFQAQ`) is the latest, still unvalidated (org shape is not enabled in the sandbox). 1.0.0-2 is `04tgK000000manZQAQ`.
- **Original vs current.** The banner compares each field's *first* original value (old value of its earliest history row, ignoring rows logged at record creation) with its current value. A field that ended up back where it started counts as unchanged, and the banner disappears when nothing differs. **Revert to original values** restores those originals. The notice is amber, with the button on the right.
