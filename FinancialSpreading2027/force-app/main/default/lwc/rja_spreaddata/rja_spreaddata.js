// Row definitions for the spread. `id` matches the DeveloperName suffix of the rja_industryavg__mdt
// record (rja_<id>) holding the industry average; `field` is the rja_finSpreadingCalc__c field;
// `labelKey` is the Custom Label holding the (translated) name. `ctx` = { labels, locale }.
const row = (id, labelKey, unit, field) => ({ id, labelKey, unit, field });

export const sections = [
  { id: 'profitability', labelKey: 'rja_section_profitability', rows: [
    row('gross', 'rja_ratio_gross', '%', 'rja_grossmargin__c'),
    row('ebitda', 'rja_ratio_ebitda', '%', 'rja_ebitdamargin__c'),
    row('operating', 'rja_ratio_operating', '%', 'rja_operatingmargin__c'),
    row('net', 'rja_ratio_net', '%', 'rja_netmargin__c'),
    row('roa', 'rja_ratio_roa', '%', 'rja_roa__c'),
    row('roe', 'rja_ratio_roe', '%', 'rja_roe__c'),
  ] },
  { id: 'liquidity', labelKey: 'rja_section_liquidity', rows: [
    row('current', 'rja_ratio_current', 'x', 'rja_currentratio__c'),
    row('quick', 'rja_ratio_quick', 'x', 'rja_quickratio__c'),
    row('cash', 'rja_ratio_cash', 'x', 'rja_cashratio__c'),
    row('workingcapital', 'rja_ratio_workingcapital', '%', 'rja_workingcapitalrevenue__c'),
  ] },
  { id: 'leverage', labelKey: 'rja_section_leverage', rows: [
    row('de', 'rja_ratio_de', 'x', 'rja_debtequity__c'),
    row('da', 'rja_ratio_da', '%', 'rja_debtassets__c'),
    row('debtebitda', 'rja_ratio_debtebitda', 'x', 'rja_debtebitda__c'),
    row('interest', 'rja_ratio_interest', 'x', 'rja_interestcoverage__c'),
    row('dscr', 'rja_ratio_dscr', 'x', 'rja_dscr__c'),
  ] },
  { id: 'efficiency', labelKey: 'rja_section_efficiency', rows: [
    row('assets', 'rja_ratio_assets', 'x', 'rja_assetturnover__c'),
    row('inv', 'rja_ratio_inv', 'x', 'rja_inventoryturnover__c'),
    row('invdays', 'rja_ratio_invdays', 'days', 'rja_dio__c'),
    row('dso', 'rja_ratio_dso', 'days', 'rja_dso__c'),
  ] },
  { id: 'cashflow', labelKey: 'rja_section_cashflow', rows: [
    row('ocf', 'rja_ratio_ocf', '%', 'rja_ocfmargin__c'),
    row('fcf', 'rja_ratio_fcf', '%', 'rja_fcfmargin__c'),
    row('ocfdebt', 'rja_ratio_ocfdebt', 'x', 'rja_ocfdebt__c'),
  ] },
];

const isNum = value => value !== null && value !== undefined && Number.isFinite(Number(value));

/** Locale-aware fixed-decimal number (French shows 1,06 and 1 234,5). */
export function formatNumber(value, digits, locale) {
  return new Intl.NumberFormat(locale, { minimumFractionDigits: digits, maximumFractionDigits: digits }).format(Number(value));
}

// Amounts are USD millions; shown compactly, e.g. 2.3 -> $2.3M, 1250 -> $1.3B, 0.4 -> $400K.
function formatMoney(millions, ctx) {
  const { labels, locale } = ctx;
  const sign = millions < 0 ? '-' : '';
  const abs = Math.abs(millions);
  if (abs >= 1e6) return `${sign}$${formatNumber(abs / 1e6, 1, locale)}${labels.rja_unit_t}`;
  if (abs >= 1e3) return `${sign}$${formatNumber(abs / 1e3, 1, locale)}${labels.rja_unit_b}`;
  if (abs >= 1) return `${sign}$${formatNumber(abs, 1, locale)}${labels.rja_unit_m}`;
  return `${sign}$${formatNumber(Math.round(abs * 1e3), 0, locale)}${labels.rja_unit_k}`;
}

export function formatValue(value, unit, ctx) {
  if (!isNum(value)) return '—';
  const n = Number(value);
  const { labels, locale } = ctx;
  if (unit === '$') return formatMoney(n, ctx);
  if (unit === '%') return `${formatNumber(n, 1, locale)}%`;
  if (unit === 'days') return `${formatNumber(Math.round(n), 0, locale)} ${labels.rja_unit_days}`;
  return `${formatNumber(n, 2, locale)}x`;
}

export const benchmarkLegend = [
  { status: 'above', symbol: '▲', labelKey: 'rja_cmp_above' },
  { status: 'equal', symbol: '=', labelKey: 'rja_cmp_equal' },
  { status: 'below', symbol: '▼', labelKey: 'rja_cmp_below' },
];
const unavailable = { status: 'unavailable', symbol: '', labelKey: 'rja_cmp_unavailable' };

export function compareBenchmark(value, benchmark, unit, ctx) {
  if (!isNum(value) || !isNum(benchmark)) return unavailable;
  if (formatValue(value, unit, ctx) === formatValue(benchmark, unit, ctx)) return benchmarkLegend[1];
  return Number(value) > Number(benchmark) ? benchmarkLegend[0] : benchmarkLegend[2];
}

export const metrics = [
  { id: 'revenue', labelKey: 'rja_metric_revenue', unit: '$', field: 'rja_revenue__c' },
  { id: 'ebitda', labelKey: 'rja_metric_ebitda', unit: '%', field: 'rja_ebitdamargin__c' },
  { id: 'current', labelKey: 'rja_metric_current', unit: 'x', field: 'rja_currentratio__c' },
  { id: 'dscr', labelKey: 'rja_metric_dscr', unit: 'x', field: 'rja_dscr__c' },
];

// current / prior are rja_finSpreadingCalc__c records (prior may be undefined).
export function metricTrend(metric, current, prior, ctx) {
  const { labels, locale } = ctx;
  const none = { text: labels.rja_trend_none, direction: 'flat' };
  if (!prior) return none;
  const now = current[metric.field];
  const previous = prior[metric.field];
  if (!isNum(now) || !isNum(previous) || (metric.unit === '$' && Number(previous) === 0)) return none;
  const delta = Number(now) - Number(previous);
  const change = metric.unit === '$' ? delta / Number(previous) * 100 : delta;
  const precision = metric.unit === 'x' ? 2 : 1;
  const rounded = Math.abs(change).toFixed(precision);
  const unit = metric.unit === '$' ? '%' : metric.unit === '%' ? ` ${labels.rja_unit_pp}` : 'x';
  const direction = Number(rounded) === 0 ? 'flat' : change < 0 ? 'down' : 'up';
  return { text: `${direction === 'down' ? '−' : direction === 'up' ? '+' : ''}${formatNumber(rounded, precision, locale)}${unit}`, direction };
}

// CSV: account and year labels, the key metric cards, then the ratio matrix
// (section, ratio, industry average and one column per visible fiscal year).
export function spreadCsv(visibleCalcs, benchmarks, metricCards = [], accountName = '', ctx) {
  const { labels } = ctx;
  const years = visibleCalcs.map(c => fiscalYearLabel(labels, c.Name));
  const rows = [];
  rows.push([labels.rja_fs_title, accountName]);
  rows.push([labels.rja_fs_fiscalyears, years.join(', ')]);
  rows.push([]);
  rows.push([labels.rja_fs_keymetrics, labels.rja_fs_col_value, labels.rja_fs_col_trend]);
  for (const card of metricCards) rows.push([card.label, card.value, card.trend]);
  rows.push([]);
  rows.push([labels.rja_fs_col_section, labels.rja_fs_col_ratio, labels.rja_fs_col_benchmark, ...years]);
  for (const section of sections) {
    for (const item of section.rows) {
      rows.push([labels[section.labelKey], labels[item.labelKey], formatValue(benchmarks[`rja_${item.id}`], item.unit, ctx), ...visibleCalcs.map(c => formatValue(c[item.field], item.unit, ctx))]);
    }
  }
  return rows.map(r => r.map(value => `"${String(value ?? '').replaceAll('"', '""')}"`).join(',')).join('\r\n');
}

/** Replaces {0}, {1}... in a label with the given values. */
export function format(template, ...values) {
  return String(template).replace(/\{(\d+)\}/g, (match, i) => (values[i] === undefined ? match : values[i]));
}

export function fiscalYearLabel(labels, year) {
  return format(labels.rja_fs_fy, year);
}
