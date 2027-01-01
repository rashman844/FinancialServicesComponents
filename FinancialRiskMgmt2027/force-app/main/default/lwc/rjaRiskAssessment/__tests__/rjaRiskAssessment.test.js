import { createElement } from 'lwc';
import { registerApexTestWireAdapter } from '@salesforce/sfdx-lwc-jest';
import { refreshApex } from '@salesforce/apex';
import RjaRiskAssessment from 'c/rjaRiskAssessment';
import getAssessment from '@salesforce/apex/RJA_RiskAssessmentController.getAssessment';
import getRatingMatrix from '@salesforce/apex/RJA_RiskAssessmentController.getRatingMatrix';
import saveAssessment from '@salesforce/apex/RJA_RiskAssessmentController.saveAssessment';
import revertLastChange from '@salesforce/apex/RJA_RiskAssessmentController.revertLastChange';
import generateAiSummary from '@salesforce/apex/RJA_RiskAssessmentController.generateAiSummary';

const assessmentAdapter = registerApexTestWireAdapter(getAssessment);
const matrixAdapter = registerApexTestWireAdapter(getRatingMatrix);

jest.mock('@salesforce/apex/RJA_RiskAssessmentController.saveAssessment', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/RJA_RiskAssessmentController.revertLastChange', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/RJA_RiskAssessmentController.generateAiSummary', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex', () => ({ refreshApex: jest.fn(() => Promise.resolve()) }), { virtual: true });

const IMPACTS = ['Low', 'Low/Med', 'Medium', 'Med/High', 'High'];
const LIKELIHOODS = ['Rare', 'Unlikely', 'Possible', 'Likely', 'Frequent'];
// Same grid as the Apex default table: rows = impact, columns = Rare..Frequent.
const GRID = [
    ['Low', 'Low', 'Low/Med', 'Low/Med', 'Med/High'],
    ['Low', 'Low', 'Low/Med', 'Med/High', 'Med/High'],
    ['Low', 'Low/Med', 'Med/High', 'Med/High', 'High'],
    ['Low/Med', 'Low/Med', 'Med/High', 'High', 'High'],
    ['Low/Med', 'Med/High', 'High', 'High', 'High']
];
const MATRIX = IMPACTS.flatMap((impact, i) => LIKELIHOODS.map((likelihood, j) => ({ impact, likelihood, rating: GRID[i][j] })));

const LAST_CHANGE = {
    changedBy: 'Pat Analyst',
    changedAt: '2026-12-29T10:00:00.000Z',
    items: [
        { field: 'rja_riskrating__c', label: 'Risk Rating', oldValue: 'High', newValue: 'Low' },
        { field: 'rja_riskimpact__c', label: 'Risk Impact', oldValue: null, newValue: 'Low' }
    ]
};

const flushPromises = () => new Promise((resolve) => setTimeout(resolve, 0));

function mount(props = {}) {
    const element = createElement('c-rja-risk-assessment', { is: RjaRiskAssessment });
    element.recordId = '001000000000001AAA';
    Object.assign(element, props);
    document.body.appendChild(element);
    return element;
}

const root = (el) => el.shadowRoot;
const combos = (el) => root(el).querySelectorAll('lightning-combobox');
const setRatingButton = (el) => root(el).querySelector('lightning-button.set-rating');
const buttonByLabel = (el, label) => [...root(el).querySelectorAll('lightning-button')].find((b) => b.label === label);
const change = (combobox, value) => combobox.dispatchEvent(new CustomEvent('change', { detail: { value } }));
const alertText = (el) => root(el).querySelector('[role="alert"]')?.textContent;

async function load(el, assessment) {
    matrixAdapter.emit(MATRIX);
    assessmentAdapter.emit({ likelihood: 'Rare', impact: 'Low', rating: 'Low', ...assessment });
    await flushPromises();
}

describe('c-rja-risk-assessment', () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.clearAllMocks();
    });

    it('shows the saved values and rating from the Party Profile', async () => {
        const el = mount();
        await load(el, { likelihood: 'Likely', impact: 'Med/High', rating: 'High' });

        const [likelihood, impact] = combos(el);
        expect(likelihood.value).toBe('Likely');
        expect(impact.value).toBe('Med/High');
        expect(root(el).querySelector('.rating strong').textContent).toBe('High');
        expect(root(el).querySelector('.rating').classList).toContain('tone-high');
    });

    it('offers the picklist values, with "-" first', async () => {
        const el = mount();
        await load(el, { likelihood: '-', impact: '-', rating: '-' });

        const [likelihood, impact] = combos(el);
        expect(likelihood.options.map((o) => o.value)).toEqual(['-', 'Frequent', 'Likely', 'Possible', 'Unlikely', 'Rare']);
        expect(impact.options.map((o) => o.value)).toEqual(['-', 'Low', 'Low/Med', 'Medium', 'Med/High', 'High']);
        expect(root(el).querySelector('.rating').classList).toContain('tone-none');
    });

    it('draws the heat map from the decision matrix and outlines the saved cell', async () => {
        const el = mount();
        await load(el, { likelihood: 'Frequent', impact: 'Low', rating: 'Med/High' });

        expect(root(el).querySelectorAll('tbody tr').length).toBe(5);
        expect(root(el).querySelectorAll('td.cell').length).toBe(25);
        const active = root(el).querySelectorAll('td.cell.active');
        expect(active.length).toBe(1);
        expect(active[0].textContent).toContain('Med/High');
        expect(root(el).querySelector('tbody tr .row-label').textContent).toBe('Frequent');
    });

    it('waits for the matrix before drawing the heat map', async () => {
        const el = mount();
        assessmentAdapter.emit({ likelihood: 'Rare', impact: 'Low', rating: 'Low' });
        await flushPromises();
        expect(root(el).querySelector('table')).toBeNull();
    });

    it('keeps Set Rating disabled until something changes', async () => {
        const el = mount();
        await load(el, {});
        expect(setRatingButton(el).disabled).toBe(true);

        change(combos(el)[0], 'Likely');
        await flushPromises();
        expect(setRatingButton(el).disabled).toBe(false);

        // Changing back to the saved value clears the pending change.
        change(combos(el)[0], 'Rare');
        await flushPromises();
        expect(setRatingButton(el).disabled).toBe(true);

        setRatingButton(el).click();
        expect(saveAssessment).not.toHaveBeenCalled();
    });

    it('saves likelihood and impact and shows the rating returned by Apex', async () => {
        saveAssessment.mockResolvedValue({ partyProfileId: 'a00', likelihood: 'Likely', impact: 'High', rating: 'High' });
        const el = mount();
        await load(el, {});
        const toasts = [];
        el.addEventListener('lightning__showtoast', (e) => toasts.push(e.detail));

        change(combos(el)[0], 'Likely');
        change(combos(el)[1], 'High');
        await flushPromises();
        setRatingButton(el).click();
        await flushPromises();

        expect(saveAssessment).toHaveBeenCalledWith({ accountId: '001000000000001AAA', likelihood: 'Likely', impact: 'High' });
        expect(refreshApex).toHaveBeenCalled();
        expect(root(el).querySelector('.rating strong').textContent).toBe('High');
        expect(toasts[0].variant).toBe('success');
        expect(setRatingButton(el).disabled).toBe(true);
    });

    it('shows an error and keeps the draft when the save fails', async () => {
        saveAssessment.mockRejectedValue({ body: { message: 'Insufficient access' } });
        const el = mount();
        await load(el, {});

        change(combos(el)[1], 'High');
        await flushPromises();
        setRatingButton(el).click();
        await flushPromises();

        expect(alertText(el)).toBe('Insufficient access');
        expect(combos(el)[1].value).toBe('High');
    });

    it('still reports success if only the cache refresh fails', async () => {
        saveAssessment.mockResolvedValue({ likelihood: 'Likely', impact: 'Low', rating: 'Low/Med' });
        refreshApex.mockRejectedValueOnce(new Error('stale'));
        const el = mount();
        await load(el, {});

        change(combos(el)[0], 'Likely');
        await flushPromises();
        setRatingButton(el).click();
        await flushPromises();

        expect(alertText(el)).toBeUndefined();
        expect(root(el).querySelector('.rating strong').textContent).toBe('Low/Med');
    });

    describe('change notification', () => {
        it('is hidden when nothing has changed yet', async () => {
            const el = mount();
            await load(el, {});
            expect(root(el).querySelector('.change-list')).toBeNull();
        });

        const lines = (el) => [...root(el).querySelectorAll('.change-list li')].map((li) => li.textContent.replace(/\u00a0/g, ' '));

        it('shows who changed what and when, with original and current values', async () => {
            const el = mount();
            await load(el, { likelihood: 'Likely', impact: 'Low', rating: 'Low', lastChange: LAST_CHANGE });

            expect(root(el).querySelector('.change-heading').textContent).toBe('Risk Rating changed by Pat Analyst on');
            // A real space separates the heading from the date (template whitespace is stripped).
            expect(root(el).querySelector('.change-heading').parentElement.innerHTML).toContain('&nbsp;');
            expect(root(el).querySelector('lightning-formatted-date-time').value).toBe(LAST_CHANGE.changedAt);
            expect(lines(el)).toEqual([
                // Likelihood did not change: just its value.
                'Risk Likelihood: Original: Likely',
                // An empty old value is shown as the "-" default.
                'Risk Impact: Original: - - Current: Low',
                'Risk Rating: Original: High - Current: Low'
            ]);
            expect([...root(el).querySelectorAll('.change-list strong')].map((n) => n.textContent)).toEqual([
                'Original:',
                'Original:',
                'Current:',
                'Original:',
                'Current:'
            ]);
        });

        it('shows the dash when an unchanged value is empty', async () => {
            const el = mount();
            await load(el, { likelihood: null, impact: null, rating: null, lastChange: { ...LAST_CHANGE, items: [] } });
            // No items means no notice at all.
            expect(root(el).querySelector('.change-list')).toBeNull();

            assessmentAdapter.emit({ likelihood: null, impact: 'Low', rating: null, lastChange: LAST_CHANGE });
            await flushPromises();
            expect(lines(el)[0]).toBe('Risk Likelihood: Original: -');
        });

        it('falls back to "Unknown user" when the name is missing', async () => {
            const el = mount();
            await load(el, { lastChange: { ...LAST_CHANGE, changedBy: null } });
            expect(root(el).querySelector('.change-notice').textContent).toContain('Risk Rating changed by Unknown user');
        });

        it('reverts to the original values and shows the result', async () => {
            revertLastChange.mockResolvedValue({ likelihood: 'Rare', impact: 'Low', rating: 'High' });
            const el = mount();
            await load(el, { lastChange: LAST_CHANGE });

            buttonByLabel(el, 'Revert to original values').click();
            await flushPromises();

            expect(revertLastChange).toHaveBeenCalledWith({ accountId: '001000000000001AAA' });
            expect(root(el).querySelector('.rating strong').textContent).toBe('High');
            // The pick lists go back to the "was" values.
            expect(combos(el)[0].value).toBe('Rare');
            expect(combos(el)[1].value).toBe('Low');
            expect(root(el).querySelector('.change-notice')).toBeNull();
        });

        it('puts likelihood and impact back even after the user had picked other values', async () => {
            revertLastChange.mockResolvedValue({ likelihood: 'Possible', impact: 'Low/Med', rating: 'Low/Med' });
            const el = mount();
            await load(el, { likelihood: 'Likely', impact: 'High', rating: 'Med/High', lastChange: LAST_CHANGE });
            change(combos(el)[0], 'Frequent');
            await flushPromises();

            buttonByLabel(el, 'Revert to original values').click();
            await flushPromises();

            expect(combos(el)[0].value).toBe('Possible');
            expect(combos(el)[1].value).toBe('Low/Med');
        });

        it('keeps the reverted values if the refresh returns a stale copy', async () => {
            revertLastChange.mockResolvedValue({ likelihood: 'Possible', impact: 'Low', rating: 'Low/Med' });
            refreshApex.mockImplementationOnce(() => {
                assessmentAdapter.emit({ likelihood: 'Likely', impact: 'Low', rating: 'Med/High', lastChange: LAST_CHANGE });
                return Promise.resolve();
            });
            const el = mount();
            await load(el, { likelihood: 'Likely', impact: 'Low', rating: 'Med/High', lastChange: LAST_CHANGE });

            buttonByLabel(el, 'Revert to original values').click();
            await flushPromises();

            expect(combos(el)[0].value).toBe('Possible');
            expect(root(el).querySelector('.rating strong').textContent).toBe('Low/Med');
        });

        it('shows an error if the revert fails', async () => {
            revertLastChange.mockRejectedValue({ body: { message: 'There is no change to revert.' } });
            const el = mount();
            await load(el, { lastChange: LAST_CHANGE });

            buttonByLabel(el, 'Revert to original values').click();
            await flushPromises();
            expect(alertText(el)).toBe('There is no change to revert.');
        });
    });

    it('warns when the default matrix is being used', async () => {
        const el = mount();
        await load(el, { usingDefaultMatrix: true });
        expect(root(el).querySelector('.matrix-warning').textContent).toContain('built-in default ratings');
    });

    it('does not warn when the decision matrix is in use', async () => {
        const el = mount();
        await load(el, { usingDefaultMatrix: false });
        expect(root(el).querySelector('.matrix-warning')).toBeNull();
    });

    describe('AI summary', () => {
        it('is hidden by default', async () => {
            const el = mount();
            await load(el, { aiSummary: 'Secret summary' });
            expect(root(el).querySelector('.summary')).toBeNull();
            expect(buttonByLabel(el, 'Generate summary')).toBeUndefined();
        });

        it('asks Apex for the summary only when enabled', async () => {
            const hidden = mount();
            await load(hidden, {});
            expect(assessmentAdapter.getLastConfig()).toEqual({ accountId: '001000000000001AAA', includeAiSummary: false });

            const shown = mount({ showAiSummary: true });
            await load(shown, {});
            expect(assessmentAdapter.getLastConfig()).toEqual({ accountId: '001000000000001AAA', includeAiSummary: true });
        });

        it('shows the stored summary when enabled', async () => {
            const el = mount({ showAiSummary: true });
            await load(el, { aiSummary: 'Visible summary' });
            expect(root(el).querySelector('.summary-text').textContent).toBe('Visible summary');
        });

        it('invites the user to generate one when none exists', async () => {
            const el = mount({ showAiSummary: 'true' });
            await load(el, {});
            expect(root(el).querySelector('.summary-text').textContent).toContain('No summary yet');
        });

        it('generates a summary on demand', async () => {
            generateAiSummary.mockResolvedValue({ likelihood: 'Rare', impact: 'Low', rating: 'Low', aiSummary: 'Fresh summary' });
            const el = mount({ showAiSummary: true });
            await load(el, {});

            buttonByLabel(el, 'Generate summary').click();
            await flushPromises();

            expect(generateAiSummary).toHaveBeenCalledWith({ accountId: '001000000000001AAA' });
            expect(root(el).querySelector('.summary-text').textContent).toBe('Fresh summary');
        });
    });

    describe('errors and loading', () => {
        it('formats array and plain errors from the wire', async () => {
            const el = mount();
            assessmentAdapter.error([{ message: 'First' }, { message: 'Second' }]);
            await flushPromises();
            expect(alertText(el)).toBe('First, Second');

            matrixAdapter.error({ message: 'Plain failure' });
            await flushPromises();
            expect(alertText(el)).toBe('Plain failure');
        });

        it('shows the platform default message when the error has no details', async () => {
            const el = mount();
            assessmentAdapter.error();
            await flushPromises();
            expect(alertText(el)).toBe('An internal server error has occurred');
        });

        it('shows a spinner until the data arrives', async () => {
            const el = mount();
            expect(root(el).querySelector('lightning-spinner')).not.toBeNull();
            await load(el, {});
            expect(root(el).querySelector('lightning-spinner')).toBeNull();
        });

        it('does not spin forever without a record', async () => {
            const el = createElement('c-rja-risk-assessment', { is: RjaRiskAssessment });
            document.body.appendChild(el);
            await flushPromises();
            expect(root(el).querySelector('lightning-spinner')).toBeNull();
        });
    });
});
