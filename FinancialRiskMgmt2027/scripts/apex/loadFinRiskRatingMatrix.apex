/**
 * Loads the "Financial Risk Rating Matrix" (rja_finriskratingmatrix) into the Business Rules Engine.
 *
 * Run once per org after the package is installed:
 *   sf apex run --file scripts/apex/loadFinRiskRatingMatrix.apex --target-org <alias>
 *
 * The script is idempotent: if the matrix already exists it is left untouched,
 * so it is safe to re-run. To change a rating later, edit the row in
 * Setup > Decision Matrices (no code change or deployment needed).
 *
 * Columns: Impact (input), Likelihood (input), Rating (output)
 */
final String MATRIX_NAME = 'rja_finriskratingmatrix';
final String MATRIX_LABEL = 'Financial Risk Rating Matrix';

// Each entry is Impact|Likelihood|Rating.
final List<String> RULES = new List<String>{
    'Low|Rare|Low', 'Low|Unlikely|Low', 'Low|Possible|Low/Med', 'Low|Likely|Low/Med', 'Low|Frequent|Med/High',
    'Low/Med|Rare|Low', 'Low/Med|Unlikely|Low', 'Low/Med|Possible|Low/Med', 'Low/Med|Likely|Med/High', 'Low/Med|Frequent|Med/High',
    'Medium|Rare|Low', 'Medium|Unlikely|Low/Med', 'Medium|Possible|Med/High', 'Medium|Likely|Med/High', 'Medium|Frequent|High',
    'Med/High|Rare|Low/Med', 'Med/High|Unlikely|Low/Med', 'Med/High|Possible|Med/High', 'Med/High|Likely|High', 'Med/High|Frequent|High',
    'High|Rare|Low/Med', 'High|Unlikely|Med/High', 'High|Possible|High', 'High|Likely|High', 'High|Frequent|High',
    '-|-|-'
};

if (![SELECT Id FROM CalculationMatrix WHERE UniqueName = :MATRIX_NAME LIMIT 1].isEmpty()) {
    System.debug('Matrix ' + MATRIX_NAME + ' already exists - nothing to do.');
    return;
}

// 1. Calculation matrix and columns
CalculationMatrix matrix = new CalculationMatrix(
    Name = MATRIX_LABEL, UniqueName = MATRIX_NAME, Type = 'Standard',
    DecisionMatrixType = 'DecisionMatrix', UsageType = 'Bre',
    Description = 'Maps Risk Impact and Risk Likelihood to a Risk Rating.');
insert matrix;

insert new List<CalculationMatrixColumn>{
    new CalculationMatrixColumn(Name = 'Impact', ApiName = 'Impact', CalculationMatrixId = matrix.Id, ColumnType = 'Input', DataType = 'Text', DisplaySequence = 1),
    new CalculationMatrixColumn(Name = 'Likelihood', ApiName = 'Likelihood', CalculationMatrixId = matrix.Id, ColumnType = 'Input', DataType = 'Text', DisplaySequence = 2),
    new CalculationMatrixColumn(Name = 'Rating', ApiName = 'Rating', CalculationMatrixId = matrix.Id, ColumnType = 'Output', DataType = 'Text', DisplaySequence = 3)
};

// Salesforce creates "<name> V1" automatically (disabled) when the matrix is inserted.
CalculationMatrixVersion matrixVersion = [
    SELECT Id FROM CalculationMatrixVersion WHERE CalculationMatrixId = :matrix.Id AND VersionNumber = 1 LIMIT 1
];

// 2. Rows
List<CalculationMatrixRow> rows = new List<CalculationMatrixRow>();
for (String rule : RULES) {
    List<String> parts = rule.split('\\|');
    rows.add(new CalculationMatrixRow(
        Name = 'Row ' + (rows.size() + 1), CalculationMatrixVersionId = matrixVersion.Id,
        InputData = JSON.serialize(new Map<String, String>{ 'Impact' => parts[0], 'Likelihood' => parts[1] }),
        OutputData = JSON.serialize(new Map<String, String>{ 'Rating' => parts[2] })));
}
insert rows;

// 3. Activate the version so it can be used by the Business Rules Engine
matrixVersion.IsEnabled = true;
matrixVersion.StartDateTime = Datetime.newInstance(2020, 1, 1);
update matrixVersion;
System.debug('Loaded ' + rows.size() + ' rows into ' + MATRIX_NAME);
