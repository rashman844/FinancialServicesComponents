// Display order for the picklists and heat map. These mirror the PartyProfile
// picklist values and the Financial Risk Rating Matrix (see RJA_RiskRatingService).
export const NONE = '-';
export const LIKELIHOODS = ['Rare', 'Unlikely', 'Possible', 'Likely', 'Frequent'];
export const IMPACTS = ['Low', 'Low/Med', 'Medium', 'Med/High', 'High'];

/** Picklist options, with "-" (not assessed) first. */
export const toOptions = (values) => [NONE, ...values].map((value) => ({ label: value, value }));

/** "Low/Med" -> "low-med", "-" -> "none". Used for the colour classes. */
export const toneOf = (rating) => (!rating || rating === NONE ? 'none' : rating.toLowerCase().replace('/', '-'));

/** Turns the Apex matrix entries into a lookup keyed by "impact|likelihood". */
export const toLookup = (entries = []) =>
    entries.reduce((lookup, { impact, likelihood, rating }) => {
        lookup[`${impact}|${likelihood}`] = rating;
        return lookup;
    }, {});
