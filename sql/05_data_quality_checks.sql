-- =====================================================================
-- 05_data_quality_checks.sql
-- Purpose : DETECT data quality issues in the raw tables and record every
--           result in a log table (dq_log). Script 06 then HANDLES them.
--
--           Each check records: what was checked, the rule used to detect
--           it, how many rows were affected, and how it is handled.
--           A count of 0 is still logged: it proves the check was run.
--
-- Output  : SELECT * FROM dq_log;   (copy this into docs/data_quality_log)
-- =====================================================================

USE capstone_diabetes_db;

DROP TABLE IF EXISTS dq_log;
CREATE TABLE dq_log (
  check_id     INT AUTO_INCREMENT PRIMARY KEY,
  dq_dimension VARCHAR(30),      -- Uniqueness, Completeness, Validity, Consistency, Integrity
  table_name   VARCHAR(50),
  check_name   VARCHAR(150),
  issue_count  INT,
  handling     VARCHAR(255),
  checked_at   DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- ---------------------------------------------------------------------
-- UNIQUENESS
-- ---------------------------------------------------------------------
-- 1. Duplicate patient records (same patient Id appears more than once)
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Uniqueness', 'raw_patients', 'Duplicate patient Id rows',
       COUNT(*) - COUNT(DISTINCT Id),
       'Keep one row per patient Id (dedup on load)'
FROM raw_patients;

-- 2. Duplicate encounter records
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Uniqueness', 'raw_encounters', 'Duplicate encounter Id rows',
       COUNT(*) - COUNT(DISTINCT Id),
       'Keep one row per encounter Id (dedup on load)'
FROM raw_encounters;

-- 3. Duplicate diagnosis rows (same patient, encounter, code and date)
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Uniqueness', 'raw_conditions', 'Duplicate diagnosis rows (patient+encounter+code+date)',
       COUNT(*) - COUNT(DISTINCT PATIENT, ENCOUNTER, CODE, START),
       'Keep one row per patient+encounter+code+date'
FROM raw_conditions;

-- 4. Duplicate lab results for the measure labs (same patient, code, time)
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Uniqueness', 'raw_observations', 'Duplicate measure lab results (patient+code+timestamp)',
       COUNT(*) - COUNT(DISTINCT PATIENT, CODE, DATE),
       'Keep one result per patient+code+timestamp (eGFR: keep the LOWER value, clinically conservative)'
FROM raw_observations
WHERE CODE IN (SELECT code FROM ref_value_set WHERE value_set IN ('HBA1C','EGFR','UACR'));

-- ---------------------------------------------------------------------
-- COMPLETENESS
-- ---------------------------------------------------------------------
-- 5. Encounters with no provider recorded
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Completeness', 'raw_encounters', 'Encounters missing PROVIDER',
       SUM(PROVIDER IS NULL OR TRIM(PROVIDER) = ''),
       'Load with provider_id = NULL; excluded from provider attribution'
FROM raw_encounters;

-- 6. Encounters with no organization recorded
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Completeness', 'raw_encounters', 'Encounters missing ORGANIZATION',
       SUM(ORGANIZATION IS NULL OR TRIM(ORGANIZATION) = ''),
       'Load with organization_id = NULL'
FROM raw_encounters;

-- 7. Encounters with no end time
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Completeness', 'raw_encounters', 'Encounters missing STOP time',
       SUM(STOP IS NULL OR TRIM(STOP) = ''),
       'Load with stop_ts = NULL (start time is used for all measure logic)'
FROM raw_encounters;

-- 8. Diagnoses with no end date (ongoing/chronic conditions such as diabetes)
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Completeness', 'raw_conditions', 'Diagnoses with blank STOP date (ongoing)',
       SUM(STOP IS NULL OR TRIM(STOP) = ''),
       'Expected for chronic conditions; blank converted to NULL = still active'
FROM raw_conditions;

-- 9. Lab results for the measure labs with a blank value
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Completeness', 'raw_observations', 'Measure lab results with blank VALUE',
       SUM(VALUE IS NULL OR TRIM(VALUE) = ''),
       'Excluded from fact_observation'
FROM raw_observations
WHERE CODE IN (SELECT code FROM ref_value_set WHERE value_set IN ('HBA1C','EGFR','UACR'));

-- ---------------------------------------------------------------------
-- VALIDITY
-- ---------------------------------------------------------------------
-- 10. Measure lab results whose value is not a number
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Validity', 'raw_observations', 'Measure lab results with non-numeric VALUE',
       SUM(TRIM(VALUE) <> '' AND TRIM(VALUE) NOT REGEXP '^-?[0-9]+(\\.[0-9]+)?$'),
       'Excluded from fact_observation'
FROM raw_observations
WHERE CODE IN (SELECT code FROM ref_value_set WHERE value_set IN ('HBA1C','EGFR','UACR'));

-- 11. A1C values outside a clinically plausible range (3% - 20%)
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Validity', 'raw_observations', 'A1C values outside plausible range (3-20%)',
       SUM(CAST(VALUE AS DECIMAL(10,2)) NOT BETWEEN 3 AND 20),
       'Test kept (counts as performed); value set to NULL, not used for control'
FROM raw_observations
WHERE CODE = '4548-4' AND TRIM(VALUE) REGEXP '^-?[0-9]+(\\.[0-9]+)?$';

-- 12. Encounter timestamps that cannot be parsed as dates
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Validity', 'raw_encounters', 'Unparseable encounter START timestamps',
       SUM(STR_TO_DATE(START, '%Y-%m-%dT%H:%i:%sZ') IS NULL),
       'Excluded (no valid date to place the encounter in time)'
FROM raw_encounters;

-- 13. Encounters that end before they start
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Validity', 'raw_encounters', 'Encounters where STOP is before START',
       SUM(STR_TO_DATE(STOP, '%Y-%m-%dT%H:%i:%sZ') < STR_TO_DATE(START, '%Y-%m-%dT%H:%i:%sZ')),
       'Load with stop_ts = NULL'
FROM raw_encounters
WHERE TRIM(STOP) <> '';

-- 14. Patient names with numeric suffixes (a Synthea artifact, e.g. "Maria123")
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Validity', 'raw_patients', 'Names containing numeric suffixes (e.g. Maria123)',
       SUM(FIRST REGEXP '[0-9]' OR LAST REGEXP '[0-9]'),
       'Digits stripped from first/last name on load'
FROM raw_patients;

-- ---------------------------------------------------------------------
-- CONSISTENCY (inconsistent coding)
-- ---------------------------------------------------------------------
-- 15. The same diagnosis code used with more than one description
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Consistency', 'raw_conditions', 'Diagnosis codes with more than one description',
       COUNT(*),
       'Codes (not descriptions) drive all logic; value sets match on code only'
FROM (SELECT CODE FROM raw_conditions GROUP BY CODE HAVING COUNT(DISTINCT DESCRIPTION) > 1) x;

-- 16. The same lab code used with more than one description or unit
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Consistency', 'raw_observations', 'Measure lab codes with more than one description or unit',
       COUNT(*),
       'Units standardized on load (eGFR -> mL/min/1.73m2)'
FROM (SELECT CODE FROM raw_observations
      WHERE CODE IN (SELECT code FROM ref_value_set WHERE value_set IN ('HBA1C','EGFR','UACR'))
      GROUP BY CODE
      HAVING COUNT(DISTINCT DESCRIPTION) > 1 OR COUNT(DISTINCT UNITS) > 1) x;

-- 17. Diagnosis rows with a code system other than SNOMED-CT
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Consistency', 'raw_conditions', 'Diagnosis rows not coded in SNOMED-CT',
       SUM(SYSTEM <> 'SNOMED-CT'),
       'Kept; diabetes value set uses SNOMED-CT codes only'
FROM raw_conditions;

-- ---------------------------------------------------------------------
-- REFERENTIAL INTEGRITY
-- ---------------------------------------------------------------------
-- 18. Encounters pointing to a patient that does not exist
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Integrity', 'raw_encounters', 'Encounters referencing unknown patient',
       COUNT(*),
       'Excluded (orphan record)'
FROM raw_encounters e
LEFT JOIN raw_patients p ON p.Id = e.PATIENT
WHERE p.Id IS NULL;

-- 19. Encounters pointing to a provider that does not exist
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Integrity', 'raw_encounters', 'Encounters referencing unknown provider',
       COUNT(*),
       'Load with provider_id = NULL'
FROM raw_encounters e
LEFT JOIN raw_providers pr ON pr.Id = e.PROVIDER
WHERE TRIM(e.PROVIDER) <> '' AND pr.Id IS NULL;

-- 20. Providers pointing to an organization that does not exist
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Integrity', 'raw_providers', 'Providers referencing unknown organization',
       COUNT(*),
       'Load with organization_id = NULL'
FROM raw_providers pr
LEFT JOIN raw_organizations o ON o.Id = pr.ORGANIZATION
WHERE o.Id IS NULL;

-- 21. Clinical events recorded after the patient's death date
INSERT INTO dq_log (dq_dimension, table_name, check_name, issue_count, handling)
SELECT 'Integrity', 'raw_encounters', 'Encounters dated after patient death',
       COUNT(*),
       'Flagged only; deceased patients are excluded from the cohort anyway'
FROM raw_encounters e
JOIN raw_patients p ON p.Id = e.PATIENT
WHERE TRIM(p.DEATHDATE) <> ''
  AND DATE(STR_TO_DATE(e.START, '%Y-%m-%dT%H:%i:%sZ')) > STR_TO_DATE(p.DEATHDATE, '%Y-%m-%d');

-- ---------------------------------------------------------------------
-- RESULT: the data quality log
-- ---------------------------------------------------------------------
SELECT check_id, dq_dimension, table_name, check_name, issue_count, handling
FROM dq_log
ORDER BY check_id;
