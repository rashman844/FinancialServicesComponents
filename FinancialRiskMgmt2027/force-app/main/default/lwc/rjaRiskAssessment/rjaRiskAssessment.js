import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getAssessment from '@salesforce/apex/RJA_RiskAssessmentController.getAssessment';
import getRatingMatrix from '@salesforce/apex/RJA_RiskAssessmentController.getRatingMatrix';
import saveAssessment from '@salesforce/apex/RJA_RiskAssessmentController.saveAssessment';
import revertLastChange from '@salesforce/apex/RJA_RiskAssessmentController.revertLastChange';
import generateAiSummary from '@salesforce/apex/RJA_RiskAssessmentController.generateAiSummary';
import { IMPACTS, LIKELIHOODS, NONE, toLookup, toneOf, toOptions } from './riskModel';

/**
 * Risk assessment for an Account.
 * Reads and writes the Account's Party Profile. Apex saves likelihood and impact, the
 * PartyProfile trigger asks the decision matrix for the rating, and we show what comes back.
 * The rating itself can also be edited by hand on the record; field history records who
 * changed it, and the banner below offers to put the previous values back.
 */
export default class RjaRiskAssessment extends LightningElement {
    @api recordId;
    /** Set in App Builder. The AI summary is hidden unless this is switched on. */
    @api showAiSummary = false;

    likelihoodOptions = toOptions([...LIKELIHOODS].reverse());
    impactOptions = toOptions(IMPACTS);
    impactColumns = IMPACTS;

    assessment = { likelihood: NONE, impact: NONE, rating: NONE };
    matrix;
    draftLikelihood;
    draftImpact;
    loaded = false;
    isBusy = false;
    loadError = '';
    actionError = '';
    statusMessage = '';

    wiredAssessment;

    get summaryEnabled() {
        return this.showAiSummary === true || this.showAiSummary === 'true';
    }

    @wire(getAssessment, { accountId: '$recordId', includeAiSummary: '$summaryEnabled' })
    wiredAssessmentResult(result) {
        this.wiredAssessment = result;
        const { data, error } = result;
        if (data) {
            this.assessment = data;
            this.loadError = '';
        } else if (error) {
            this.loadError = this.reduceError(error);
        }
        this.loaded = Boolean(data || error);
    }

    @wire(getRatingMatrix)
    wiredMatrix({ data, error }) {
        if (data) {
            this.matrix = toLookup(data);
        } else if (error) {
            this.loadError = this.reduceError(error);
        }
    }

    // ---- state -----------------------------------------------------------

    get showSpinner() {
        return this.isBusy || (Boolean(this.recordId) && !this.loaded);
    }

    get errorMessage() {
        return this.actionError || this.loadError;
    }

    get hasError() {
        return Boolean(this.errorMessage);
    }

    // ---- form --------------------------------------------------------------

    get likelihoodValue() {
        return this.draftLikelihood ?? this.assessment.likelihood ?? NONE;
    }

    get impactValue() {
        return this.draftImpact ?? this.assessment.impact ?? NONE;
    }

    get hasChanges() {
        return this.likelihoodValue !== (this.assessment.likelihood ?? NONE) || this.impactValue !== (this.assessment.impact ?? NONE);
    }

    get setRatingDisabled() {
        return !this.hasChanges || this.isBusy;
    }

    // ---- rating and banners --------------------------------------------------

    get rating() {
        return this.assessment.rating || NONE;
    }

    get ratingClass() {
        return `rating tone-${toneOf(this.rating)}`;
    }

    get showDefaultMatrixWarning() {
        return this.assessment.usingDefaultMatrix === true;
    }

    get lastChange() {
        return this.assessment.lastChange;
    }

    get showChangeNotice() {
        return Boolean(this.lastChange?.items?.length);
    }

    get changedBy() {
        return this.lastChange?.changedBy || 'Unknown user';
    }

    get changedAt() {
        return this.lastChange?.changedAt;
    }

    /**
     * One line per risk field, always in the same order. A field that changed shows
     * Original and Current; one that did not shows just its (unchanged) value as Original.
     */
    get changeItems() {
        const changes = new Map((this.lastChange?.items ?? []).map((item) => [item.field, item]));
        return [
            { field: 'rja_risklikelihood__c', label: 'Risk Likelihood', value: this.assessment.likelihood },
            { field: 'rja_riskimpact__c', label: 'Risk Impact', value: this.assessment.impact },
            { field: 'rja_riskrating__c', label: 'Risk Rating', value: this.assessment.rating }
        ].map(({ field, label, value }) => {
            const change = changes.get(field);
            return {
                key: field,
                label,
                changed: Boolean(change),
                original: change ? change.oldValue || NONE : value || NONE,
                current: change ? change.newValue || NONE : undefined
            };
        });
    }

    get summaryText() {
        return this.assessment.aiSummary;
    }

    get hasSummary() {
        return Boolean(this.summaryText);
    }

    // ---- heat map --------------------------------------------------------------

    get hasMatrix() {
        return Boolean(this.matrix);
    }

    get legend() {
        return IMPACTS.map((label) => ({ label, swatch: `swatch tone-${toneOf(label)}` }));
    }

    get rows() {
        const savedLikelihood = this.assessment.likelihood;
        const savedImpact = this.assessment.impact;
        return [...LIKELIHOODS].reverse().map((likelihood, index) => ({
            likelihood,
            first: index === 0,
            cells: IMPACTS.map((impact) => {
                const rating = this.matrix?.[`${impact}|${likelihood}`] ?? NONE;
                const active = likelihood === savedLikelihood && impact === savedImpact;
                return {
                    impact,
                    rating,
                    active,
                    className: `cell tone-${toneOf(rating)}${active ? ' active' : ''}`
                };
            })
        }));
    }

    // ---- handlers -----------------------------------------------------------------

    handleLikelihoodChange(event) {
        this.draftLikelihood = event.detail.value;
        this.statusMessage = '';
    }

    handleImpactChange(event) {
        this.draftImpact = event.detail.value;
        this.statusMessage = '';
    }

    handleSetRating() {
        if (this.setRatingDisabled) {
            return;
        }
        return this.runAction(
            () => saveAssessment({ accountId: this.recordId, likelihood: this.likelihoodValue, impact: this.impactValue }),
            () => `Rating set to ${this.rating}.`,
            'Risk rating updated'
        );
    }

    handleRevert() {
        return this.runAction(() => revertLastChange({ accountId: this.recordId }), () => 'Previous values restored.', 'Values reverted');
    }

    handleGenerateSummary() {
        return this.runAction(() => generateAiSummary({ accountId: this.recordId }), () => 'AI summary updated.', 'AI summary updated');
    }

    /**
     * Runs an Apex call, shows the outcome, then refreshes the cached wire so other
     * components on the page see the change too.
     */
    async runAction(call, message, toastTitle) {
        this.isBusy = true;
        this.actionError = '';
        let result;
        try {
            result = await call();
            this.applyAssessment(result);
            this.statusMessage = message();
            this.dispatchEvent(new ShowToastEvent({ title: toastTitle, message: this.statusMessage, variant: 'success' }));
        } catch (error) {
            this.actionError = this.reduceError(error);
            this.isBusy = false;
            return;
        }
        try {
            await refreshApex(this.wiredAssessment);
        } catch (error) {
            // The save worked; a failed refresh only means the cached copy is stale until next load.
        }
        // The refresh re-runs the cached wire, which can briefly hand back the pre-save copy.
        // What Apex just returned is the newest data, so it wins.
        this.applyAssessment(result);
        this.isBusy = false;
    }

    /**
     * Shows a server result and pushes it into the pick lists. The drafts are cleared and the
     * combo boxes are also set directly, because a base combo box keeps what the user last
     * picked and would otherwise ignore a value that changed behind its back (e.g. a revert).
     */
    applyAssessment(result) {
        this.assessment = result;
        this.draftLikelihood = undefined;
        this.draftImpact = undefined;
        const [likelihood, impact] = this.template.querySelectorAll('lightning-combobox');
        if (likelihood) {
            likelihood.value = result.likelihood ?? NONE;
        }
        if (impact) {
            impact.value = result.impact ?? NONE;
        }
    }

    reduceError(error) {
        const body = error?.body;
        if (Array.isArray(body)) {
            return body.map((e) => e.message).join(', ');
        }
        return body?.message || error?.message || 'Unknown error';
    }
}
