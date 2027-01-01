import { NONE, IMPACTS, LIKELIHOODS, toLookup, toneOf, toOptions } from '../riskModel';

describe('riskModel', () => {
    it('lists the picklist values in display order', () => {
        expect(IMPACTS).toEqual(['Low', 'Low/Med', 'Medium', 'Med/High', 'High']);
        expect(LIKELIHOODS).toEqual(['Rare', 'Unlikely', 'Possible', 'Likely', 'Frequent']);
    });

    it('builds options with the "not assessed" value first', () => {
        expect(toOptions(['A'])).toEqual([
            { label: NONE, value: NONE },
            { label: 'A', value: 'A' }
        ]);
    });

    it('maps ratings to css tones', () => {
        expect(toneOf('Low/Med')).toBe('low-med');
        expect(toneOf('Med/High')).toBe('med-high');
        expect(toneOf('-')).toBe('none');
        expect(toneOf(undefined)).toBe('none');
    });

    it('builds a lookup keyed by impact and likelihood', () => {
        expect(toLookup([{ impact: 'Low', likelihood: 'Rare', rating: 'Low' }])).toEqual({ 'Low|Rare': 'Low' });
        expect(toLookup()).toEqual({});
    });
});
