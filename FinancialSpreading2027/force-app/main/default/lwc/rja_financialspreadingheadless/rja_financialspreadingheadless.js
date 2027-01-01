import { api, wire, LightningElement } from 'lwc';
import LANG from '@salesforce/i18n/lang';
import LOCALE from '@salesforce/i18n/locale';
import getSpreadData from '@salesforce/apex/rja_finspreadingcontroller.getSpreadData';
import getLabels from '@salesforce/apex/rja_finspreadingcontroller.getLabels';
import renameUploadedFiles from '@salesforce/apex/rja_finspreadingcontroller.renameUploadedFiles';
import { LABELS } from 'c/rja_labels';
import { benchmarkLegend, compareBenchmark, fiscalYearLabel, format, formatValue, metrics, metricTrend, sections, spreadCsv } from 'c/rja_spreaddata';

// SLDS badge and text colour utilities; no custom colours.
const BADGE_CLASS = {
    above: 'slds-badge slds-theme_success',
    equal: 'slds-badge',
    below: 'slds-badge slds-theme_warning',
    unavailable: 'slds-text-color_weak',
};
const TREND_CLASS = {
    up: 'slds-text-color_success',
    down: 'slds-text-color_error',
    flat: 'slds-text-color_weak',
};

/*
 * Language: all text comes from Custom Labels, so it follows the user's Salesforce language
 * (English default, French translation). If the Salesforce language is English but the browser
 * language is French, French is used instead (labels are fetched from Apex in French) and numbers
 * and dates follow the browser locale. Any other combination keeps the Salesforce language.
 */
/*
 * Headless variant: no record-page, navigation or base-component dependencies, so it can be hosted
 * anywhere (app/home page, Experience Cloud, Lightning Out). The host supplies accountId (and
 * optionally accountName) and handles the events this widget fires:
 *   - uploadrequest  detail { files: File[], accountId }   host uploads, then calls reportUploaded()
 *   - openreport     detail { documentId }                 host opens the file preview
 *   - exportspread   detail { fileName, csv }              fired in addition to the built-in CSV download
 * Markup and SLDS styling match c-rja-financial-spreading.
 */
export default class RjaFinancialSpreadingHeadless extends LightningElement {
    @api accountId;
    @api accountName = '';
    get recordId() { return this.accountId; }
    labels = LABELS;
    locale = LOCALE;
    langAttr = (LANG || 'en').split(/[-_]/)[0];
    calcs = [];
    benchmarks = {};
    hiddenYears = [];
    openSections = ['profitability'];
    uploadOpen = false;
    uploadStatus = '';
    files = [];
    loaded = false;
    errorMessage = '';
    acceptedReportFormats = ['.pdf', '.xlsx', '.xls', '.csv'];

    connectedCallback() {
        const sfLang = (LANG || '').toLowerCase();
        const browser = (typeof navigator !== 'undefined' && navigator.language) || '';
        if (sfLang.startsWith('en') && browser.toLowerCase().startsWith('fr')) {
            this.locale = browser;
            this.langAttr = 'fr';
            getLabels({ language: 'fr', keys: Object.keys(LABELS) })
                .then(french => { this.labels = { ...LABELS, ...french }; })
                .catch(() => { /* keep the English labels */ });
        }
    }

    @wire(getSpreadData, { accountId: '$accountId' })
    wiredSpread({ data, error }) {
        if (data) {
            this.calcs = data.calcs || [];
            this.benchmarks = data.benchmarks || {};
            this.files = data.files || [];
            this.errorMessage = '';
            this.loaded = true;
        } else if (error) {
            this.calcs = [];
            this.files = [];
            this.errorMessage = (error.body && error.body.message) || this.labels.rja_fs_error_load;
            this.loaded = true;
        }
    }

    get ctx() { return { labels: this.labels, locale: this.locale }; }
    get acceptedAttr() { return this.acceptedReportFormats.join(','); }
    get eyebrow() { return this.accountName ? this.accountName.toUpperCase() : this.labels.rja_fs_default_eyebrow; }
    get hasData() { return this.calcs.length > 0; }
    get noData() { return this.loaded && !this.errorMessage && !this.hasData; }
    get hasError() { return !!this.errorMessage; }
    get visibleCalcs() { return this.calcs.filter(c => !this.hiddenYears.includes(c.Id)); }
    get latest() { return this.visibleCalcs[0]; }
    get uploadExpanded() { return String(this.uploadOpen); }
    get uploadHidden() { return !this.uploadOpen; }
    get uploadDestination() {
        return this.recordId ? this.labels.rja_fs_upload_dest_record : this.labels.rja_fs_upload_dest_private;
    }
    get noFiles() { return this.files.length === 0; }
    get yearLabel() { return this.latest ? format(this.labels.rja_fs_fy_label, this.latest.Name) : this.labels.rja_fs_no_year; }
    get columnCount() { return this.visibleCalcs.length + 2; }
    get allOpen() { return this.openSections.length === sections.length; }
    get expandLabel() { return this.allOpen ? this.labels.rja_fs_collapse_all : this.labels.rja_fs_expand_all; }
    get yearButtons() {
        return this.calcs.map(c => {
            const active = !this.hiddenYears.includes(c.Id);
            return {
                id: c.Id, year: c.Name, pressed: String(active), symbol: active ? '✓' : '+',
                ariaLabel: format(this.labels.rja_fs_year_aria, c.Name),
                className: active ? 'slds-button slds-button_brand' : 'slds-button slds-button_neutral',
            };
        });
    }
    get columnHeaders() {
        return this.visibleCalcs.map(c => ({
            id: c.Id, label: fiscalYearLabel(this.labels, c.Name),
            className: c === this.latest ? 'slds-text-align_right slds-theme_shade' : 'slds-text-align_right',
        }));
    }
    get comparisonLegend() {
        return benchmarkLegend.map(item => ({ ...item, label: this.labels[item.labelKey], badgeClass: BADGE_CLASS[item.status] }));
    }
    get metricCards() {
        const current = this.latest;
        const prior = current ? this.calcs[this.calcs.indexOf(current) + 1] : undefined;
        return metrics.map(metric => {
            const trend = current && metricTrend(metric, current, prior, this.ctx);
            const label = this.labels[metric.labelKey];
            const value = current ? formatValue(current[metric.field], metric.unit, this.ctx) : '—';
            const trendText = trend && trend.direction !== 'flat'
                ? format(this.labels.rja_trend_vs, trend.text, prior.Name)
                : (trend ? trend.text : this.labels.rja_trend_select);
            return {
                id: metric.id, label, value, trend: trendText,
                ariaLabel: format(this.labels.rja_trend_card_aria, label, value, trendText),
                trendClass: trend && trend.direction !== 'flat' ? TREND_CLASS[trend.direction] : TREND_CLASS.flat,
            };
        });
    }
    get sectionGroups() {
        return sections.map(section => {
            const open = this.openSections.includes(section.id);
            const label = this.labels[section.labelKey];
            return {
                id: section.id, label, open, expanded: String(open), count: section.rows.length,
                ariaLabel: format(this.labels.rja_fs_section_aria, label, section.rows.length),
                chevron: open ? '▾' : '▸',
                rows: section.rows.map(r => {
                    const benchmark = this.benchmarks[`rja_${r.id}`];
                    const rowLabel = this.labels[r.labelKey];
                    return {
                        id: r.id, label: rowLabel, benchmark: formatValue(benchmark, r.unit, this.ctx),
                        cells: this.visibleCalcs.map(c => {
                            const value = c[r.field];
                            const comparison = compareBenchmark(value, benchmark, r.unit, this.ctx);
                            return {
                                id: c.Id, value: formatValue(value, r.unit, this.ctx),
                                symbol: comparison.symbol, comparisonLabel: this.labels[comparison.labelKey],
                                badgeClass: BADGE_CLASS[comparison.status],
                                className: c === this.latest ? 'slds-text-align_right slds-theme_shade slds-text-title_bold number' : 'slds-text-align_right number',
                            };
                        }),
                    };
                }),
            };
        });
    }
    get sourceDocuments() {
        const dateFormat = new Intl.DateTimeFormat(this.locale, { dateStyle: 'medium' });
        return this.files.map(f => {
            const name = f.extension ? `${f.title}.${f.extension}` : f.title;
            const years = (f.fiscalYears || []).map(y => fiscalYearLabel(this.labels, y)).join(', ');
            const uploaded = f.uploaded ? `${format(this.labels.rja_fs_uploaded, dateFormat.format(new Date(f.uploaded)))} · ` : '';
            return { id: f.documentId, name, label: format(this.labels.rja_fs_open_file_aria, name), detail: `${uploaded}${years}` };
        });
    }
    toggleYear(event) {
        const id = event.currentTarget.dataset.id;
        this.hiddenYears = this.hiddenYears.includes(id) ? this.hiddenYears.filter(y => y !== id) : [...this.hiddenYears, id];
    }
    toggleSection(event) {
        const id = event.currentTarget.dataset.section;
        this.openSections = this.openSections.includes(id) ? this.openSections.filter(s => s !== id) : [...this.openSections, id];
    }
    toggleAll() { this.openSections = this.allOpen ? [] : sections.map(s => s.id); }
    toggleUpload() { this.uploadOpen = !this.uploadOpen; }
    handleFilesChosen(event) {
        const files = Array.from(event.target.files || []);
        if (!files.length) return;
        this.dispatchEvent(new CustomEvent('uploadrequest', { detail: { files, accountId: this.accountId } }));
    }
    /** Host calls this once its upload completed; renames the files, which starts the extraction. */
    @api
    async reportUploaded(documentIds, names = []) {
        try {
            // Appends _FinRep before the extension (file1.pdf -> file1_FinRep.pdf).
            const renamed = await renameUploadedFiles({ documentIds });
            const out = documentIds.map((id, i) => renamed[id] || names[i] || id);
            this.uploadStatus = format(this.labels.rja_fs_upload_ok, out.join(', '));
        } catch (e) {
            this.uploadStatus = this.labels.rja_fs_upload_err;
        }
    }
    openReport(event) {
        this.dispatchEvent(new CustomEvent('openreport', { detail: { documentId: event.currentTarget.dataset.id } }));
    }
    exportSpread() {
        if (!this.hasData) return;
        const csv = spreadCsv(this.visibleCalcs, this.benchmarks, this.metricCards, this.accountName, this.ctx);
        const safeName = (this.accountName || 'account').replace(/[^a-z0-9]+/gi, '_').replace(/^_+|_+$/g, '');
        const link = this.template.querySelector('a[data-export]');
        // Data URI (with BOM so Excel reads UTF-8) works under Lightning Web Security, unlike a blob link.
        link.href = `data:text/csv;charset=utf-8,${encodeURIComponent(`\uFEFF${csv}`)}`;
        link.download = `${safeName}_financial_spread.csv`;
        link.click();
        this.dispatchEvent(new CustomEvent('exportspread', { detail: { fileName: link.download, csv } }));
    }
}
