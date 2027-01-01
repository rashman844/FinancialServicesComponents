# Financial Risk Rating

Lets a risk team set a **Risk Likelihood** and **Risk Impact** for an Account and see the resulting **Risk Rating**, which is looked up in a Business Rules Engine decision matrix. The data is stored on the Account's **Party Profile**.

| | |
|---|---|
| Package | RJA Financial Risk Rating (unlocked 2GP, no namespace) |
| Package Id | `0HogK0000006s5lSAA` |
| Version | 1.0.0-3 — `04tgK000000mblFQAQ` (created with `--skip-validation`, see [Packaging status](#packaging-status)) |
| API version | 68.0 |

## How it works

```
User sets Likelihood + Impact (LWC or Flow)
        │  saves
        ▼
PartyProfile (rja_risklikelihood__c, rja_riskimpact__c)
        │  before insert / before update trigger
        ▼
RJA_RiskRatingService ──► decision matrix  rja_finriskratingmatrix
        │                   (falls back to a built-in copy if the matrix is missing)
        ▼
PartyProfile.rja_riskrating__c  ──► shown in the LWC / Flow
```

Rating rules:

- On insert, and whenever Impact or Likelihood changes, the rating is looked up in the matrix.
- **Users can override the rating by hand** (it is editable on the record). Field history records every change. The Risk Assessment component shows an amber banner with, for each of likelihood, impact and rating, the **Original** value (before its first recorded change, ignoring the values set when the record was created) and the **Current** value, who made the latest change and when, and a **Revert to original values** button that restores the originals.
- If a save changes the rating *and* the inputs together (which is what Revert does), the rating you supplied is kept instead of being recalculated.

## What is in the package

| Component | Type | Purpose |
|---|---|---|
| `rja_riskrating__c`, `rja_riskimpact__c`, `rja_risklikelihood__c` | Picklist fields on PartyProfile | Default `-`, history tracking on |
| `rja_airisksummary__c` | Long Text Area (131000) on PartyProfile | AI risk summary, history tracking on |
| `RJA_PartyProfileTrigger` | Apex trigger | Sets the rating before save |
| `RJA_PartyProfileTriggerHandler` | Apex class | Trigger logic (bulk safe, one matrix load per transaction) |
| `RJA_RiskRatingService` | Apex class | Matrix lookup with fall back |
| `RJA_RiskAssessmentController` | Apex class | Backs the LWC (get / save / revert / generate summary, runs in user mode) |
| `RJA_RiskHistoryService` | Apex class | Reads field history for the "last change" banner and revert |
| `RJA_AiSummaryService` | Apex class | Runs the AI summary prompt template (mock result if unavailable) |
| `rjaRiskAssessment` | Lightning web component | Account record page component |
| `rja_setriskrating` | Screen flow ("Set Risk Rating") | Same capability as a flow, with reference tables |
| `Account.rja_Set_Risk_Rating` | Quick action | Launches the flow from an Account |
| `rja_labrjariskrating` | Permission set ("LabRJARiskRating") | Object, field, Apex and flow access |
| `RJA_Business_Account_Record_Page`, `Account` view override | Lightning page | Puts the component on Business Accounts |
| Test classes (`RJA_*Test`, `RJA_TestDataFactory`) | Apex | 57 tests in the development sandbox; 100% on all classes except two (see below) |

Not in the package:

- The decision matrix **rows** (data) — loaded by `scripts/apex/loadFinRiskRatingMatrix.apex`.
- `prompt-templates/` — the *Risk Management AI Summary* flex prompt template (`rja_riskmgmtaIsummary`). It needs Prompt Builder, which not every org has.
- `activation/` — the Account view override that makes the Business Account page the default. Kept out so installing the package never replaces an org's existing Account page.

## Dependencies

The package has no package dependencies, but the target org needs:

1. **Party Profile (`PartyProfile` object)** — part of Financial Services Cloud / the party data model. The package will not install without it.
2. **Business Rules Engine / Decision Matrices** — for the rating matrix. Without it the solution still works using the built-in copy of the matrix, but ratings can then only be changed in code.
3. **Lightning Experience** and Flow (screen flows).
4. *(Optional)* **Prompt Builder / Einstein generative AI**, only for the AI summary. Without it the summary button returns a labelled mock result.
5. Permission set licence for Party Profile for any user who is assigned the permission set (the same licence you already use for Party Profile).

## The rating matrix

Matrix `rja_finriskratingmatrix` — *Financial Risk Rating Matrix*. Columns: Impact (in), Likelihood (in), Rating (out).

| Impact \ Likelihood | Rare | Unlikely | Possible | Likely | Frequent |
|---|---|---|---|---|---|
| **Low** | Low | Low | Low/Med | Low/Med | Med/High |
| **Low/Med** | Low | Low | Low/Med | Med/High | Med/High |
| **Medium** | Low | Low/Med | Med/High | Med/High | High |
| **Med/High** | Low/Med | Low/Med | Med/High | High | High |
| **High** | Low/Med | Med/High | High | High | High |
| `-` / `-` | `-` | | | | |

Any other combination that includes `-` gives `-`. To change a rating, edit the row in **Setup > Decision Matrices**; no deployment is needed (the matrix is read once per transaction).

## Deploying

### Option A: install the package

```bash
sf package install --package 04tgK000000mblFQAQ --target-org <alias> --wait 20 --security-type AdminsOnly
```

### Option B: deploy the source

```bash
sf project deploy start --source-dir force-app --target-org <alias> --test-level RunLocalTests
```

### After either option

1. **Load the matrix rows** (once per org; safe to re-run):

   ```bash
   sf apex run --file scripts/apex/loadFinRiskRatingMatrix.apex --target-org <alias>
   ```

2. **Assign the permission set** to users who will set ratings:

   ```bash
   sf org assign permset --name rja_labrjariskrating --on-behalf-of <username> --target-org <alias>
   ```

3. **Page placement**: the package contains *Business Account Record Page*, but does not activate it. To use it, assign it in Lightning App Builder (ideally only to your business-account record type), or deploy `activation/` to make it the org default for Accounts. If you already have an Account page, drag **Risk Assessment** onto that instead.
4. *(Optional)* Deploy the AI summary prompt template once Prompt Builder is enabled: `sf project deploy start -d prompt-templates --target-org <alias>`.
5. *(Optional)* Add the **Set Risk Rating** quick action to the Account page layout / highlights panel.

## Using the components

### Risk Assessment (LWC)

Place on an Account record page. Pick a likelihood and impact, then select **Set Rating**. The values are saved to the Party Profile (created if the Account has none), the trigger sets the rating, and the component shows it with the heat map outlining the saved combination.

| Property | Default | Description |
|---|---|---|
| `showAiSummary` | `false` | Shows the *AI Risk Summary* panel and a **Generate summary** button. Off by default; when off the summary is not even sent to the browser. |

**Generate summary** calls `RJA_AiSummaryService`, which runs the prompt template `rja_riskmgmtaIsummary` (*Risk Management AI Summary*, input: the Account record) through the standard *Prompt Template* action and stores the text in `rja_airisksummary__c`. The template is a **placeholder that returns a fixed mock result**; replace its prompt later, no code change is needed. If the template cannot run, the service returns a clearly labelled `MOCK RESULT:` text.

The component also shows a warning banner if the decision matrix cannot be read and the built-in default ratings are being used.

### Set Risk Rating (flow)

Screen flow for an Account (`recordId` is passed in). It finds the Account's Party Profile, or creates one named after the Account, then shows Risk Likelihood and Risk Impact side by side with the current Risk Rating (read only). Below are two reference tables describing each level; they are plain Display Text elements, so edit them in Flow Builder to change the wording. **Finish** saves likelihood and impact and the trigger updates the rating.

## Testing

```bash
sf apex run test --test-level RunLocalTests --code-coverage --result-format human --wait 20 --target-org <alias>
npm install
npm run test:unit:coverage   # 31 Jest tests
```

## Validation status

Last validated on 1 January 2027 against the `riskmgmt` sandbox:

| Check | Result |
|---|---|
| `sf project deploy start --dry-run -d force-app` | Succeeded, 22 of 22 components, no errors |
| `sf apex run test --test-level RunLocalTests` | 57 of 57 tests passed, 92% test-run coverage |
| `sf project deploy start --dry-run -d activation` | Succeeded |
| `sf project deploy start --dry-run -d prompt-templates` | Fails in orgs without Prompt Builder ("Not available for deploy for this organization"); expected, see [Dependencies](#dependencies) |

## Repository layout

Only `force-app/` is in the package. The other folders are optional or for development:

| Path | Purpose |
|---|---|
| `force-app/` | The package source |
| `prompt-templates/`, `activation/` | Optional deploys, not in the package (see above) |
| `scripts/apex/` | Loads the decision matrix rows after deploy |
| `config/project-scratch-def.json` | Scratch org definition used when creating a package version |
| `docs/CHANGES.md` | Change log |
| `package.json`, `jest.config.js` | Jest setup for the LWC tests (`__tests__` folders are excluded from deploys by `.forceignore`) |

## Packaging status

Versions `1.0.0-1` to `1.0.0-3` were built with `--skip-validation` because the Dev Hub cannot create a scratch org that contains the Party Profile object (it needs Financial Services Cloud, which is not available as a scratch org feature). Consequences:

- It installs into sandboxes and dev orgs, but **it cannot be promoted** to a released version.
- To release, create the version from a scratch org based on an org shape or snapshot of an FSC org, then run `sf package version create --code-coverage` and `sf package version promote`.
- Apex tests pass in the development sandbox: 100% coverage on every class except `RJA_AiSummaryService` (89%) and `RJA_RiskHistoryService` (98%). The uncovered lines are the real platform prompt call and the history query mapping; the platform cannot run a prompt template, or create field history rows, inside a unit test.
- A validated version needs an org shape: enable *Scratch Org Shape* in the source org (Setup), run `sf org create shape`, then put the returned shape id in `config/project-scratch-def.json` as `sourceOrg`.
- The rating user in the Apex tests is an admin profile whose only access to the new fields comes from the permission set. A minimal-profile test is not possible because Party Profile access comes from licences that cannot be assigned in a unit test.
