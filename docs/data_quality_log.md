# Data Quality Log

Data quality was checked in two stages:

1. **Extract** (`etl/prepare_source_files.py`): row counts read vs. written for each file are saved to `extract_log.csv`.
2. **Load** (`sql/05_data_quality_checks.sql`): 21 rule-based checks across five data quality dimensions (uniqueness, completeness, validity, consistency, referential integrity). Each result is written to the `dq_log` table, and `sql/06_transform_load_clean.sql` applies the handling rule.

> **Fill in the "Rows affected" column with your own numbers.** Run `SELECT * FROM dq_log;` (or open `analysis/data/dq_log.csv`). The values shown in brackets came from a development run on a separate Synthea dataset and will be close to, but not the same as, yours.

## Check results

| # | Dimension | Check | How it was detected | Rows affected | Handling |
|---|---|---|---|---|---|
| 1 | Uniqueness | Duplicate patient records | `COUNT(*) - COUNT(DISTINCT Id)` | [0] | Keep one row per Id (`ROW_NUMBER()`) |
| 2 | Uniqueness | Duplicate encounters | Same, on encounter Id | [0] | Keep one row per Id |
| 3 | Uniqueness | Duplicate diagnoses | Same, on patient+encounter+code+date | [0] | Keep one row |
| 4 | Uniqueness | Duplicate measure lab results | Same, on patient+code+timestamp | [37,461] | Keep one; for eGFR keep the lower value |
| 5 | Completeness | Encounters missing provider | Blank PROVIDER | [0] | provider_id = NULL |
| 6 | Completeness | Encounters missing organization | Blank ORGANIZATION | [0] | organization_id = NULL |
| 7 | Completeness | Encounters missing stop time | Blank STOP | [0] | stop_ts = NULL |
| 8 | Completeness | Diagnoses with no end date | Blank STOP | [99,997] | Expected for chronic disease; NULL = active |
| 9 | Completeness | Lab results with blank value | Blank VALUE | [0] | Excluded |
| 10 | Validity | Non-numeric lab values | Regex `^-?[0-9]+(\.[0-9]+)?$` | [0] | Excluded |
| 11 | Validity | A1C outside plausible range (3–20%) | Numeric range test | [9,278] | Test kept (it was performed); value set to NULL |
| 12 | Validity | Unparseable encounter dates | `STR_TO_DATE` returns NULL | [0] | Excluded |
| 13 | Validity | Encounter ends before it starts | STOP < START | [0] | stop_ts = NULL |
| 14 | Validity | Names with numeric suffixes | Regex `[0-9]` | [all patients] | Digits stripped |
| 15 | Consistency | One diagnosis code, several descriptions | `COUNT(DISTINCT DESCRIPTION) > 1` per code | [0] | Logic matches on codes only |
| 16 | Consistency | One lab code, several descriptions or units | Same, per code | [1] | eGFR units standardized |
| 17 | Consistency | Diagnoses not coded in SNOMED-CT | SYSTEM ≠ 'SNOMED-CT' | [0] | Kept |
| 18 | Integrity | Encounters for unknown patients | LEFT JOIN to patients, no match | [0] | Excluded (orphans) |
| 19 | Integrity | Encounters for unknown providers | LEFT JOIN to providers, no match | [0] | provider_id = NULL |
| 20 | Integrity | Providers for unknown organizations | LEFT JOIN to organizations, no match | [0] | organization_id = NULL |
| 21 | Integrity | Encounters after the patient's death | START > DEATHDATE | [1,302] | Flagged; deceased patients are excluded from the cohort |

## Main findings to discuss in the report

**1. Duplicate eGFR results (check 4).** Synthea often records two eGFR results with the same timestamp and different values, for example 147.3 and 86.5. Keeping both would double-count, and keeping one at random would make the results irreproducible. **Decision:** keep the lower value, a clinically conservative choice because it is more likely to flag reduced kidney function. It also makes the ETL deterministic.

**2. Implausible A1C values (check 11).** Some A1C results are below 3%, which isn't physiologically plausible, and all of them belong to patients with diabetes. Dropping the rows would wrongly make those patients look untested. **Decision:** the row is kept, so the test counts as performed for M1, but the value is set to NULL (`is_value_valid = 0`). Following the HEDIS convention, a patient with no valid result in the period counts as "not in control" for M2. The cost estimate reports this group separately.

**3. Inconsistent eGFR units (check 16).** The same LOINC code appears with two unit strings (`mL/min` and `mL/min/{1.73_m2}`). Both represent the same measurement. **Decision:** standardize to `mL/min/1.73m2`.

**4. Events after death (check 21).** A small number of encounters are dated after the patient's recorded death, a known synthetic-data artifact. **Decision:** flag only. The cohort rule "alive on the last day of the measurement period" already excludes these patients.

**5. Checks returning 0.** Synthea produces structurally clean data, so many checks find nothing. They're kept because they document that the issue was tested for, and the same pipeline would catch these problems in real EHR data.

## Validation (sql/10_validate_measures.sql)

- **Independent recalculation:** each measure flag was recalculated straight from the raw tables and compared to `patient_care_gaps`. Result: [0] mismatches for every measure.
- **Cohort size:** recalculated from the raw tables. Result: [matches] `cohort_diabetes`.
- **Manual chart review:** 5 patients (3 with gaps, 2 without) were reviewed against their raw lab and procedure records.
