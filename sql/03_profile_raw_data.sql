-- =====================================================================
-- 03_profile_raw_data.sql
-- Purpose : Explore the raw data BEFORE designing the clean tables.
--           Run each query one at a time (put your cursor on it and press
--           Ctrl+Enter) and look at the results.
-- =====================================================================

USE capstone_diabetes_db;

-- 1. What do the date/time values look like? (timestamps are ISO 8601,
--    e.g. 2019-02-17T05:07:38Z; condition dates are plain YYYY-MM-DD)
SELECT START, STOP FROM raw_encounters LIMIT 5;
SELECT START, STOP FROM raw_conditions LIMIT 5;

-- 2. Which encounter types (classes) exist?
SELECT ENCOUNTERCLASS, COUNT(*) AS encounters
FROM raw_encounters
GROUP BY ENCOUNTERCLASS
ORDER BY encounters DESC;

-- 3. Which diabetes-related diagnoses exist, and for how many patients?
SELECT CODE, DESCRIPTION, COUNT(DISTINCT PATIENT) AS patients
FROM raw_conditions
WHERE DESCRIPTION LIKE '%diabet%'
GROUP BY CODE, DESCRIPTION
ORDER BY patients DESC;

-- 4. Which lab results needed for the measures exist?
--    4548-4  = Hemoglobin A1c
--    33914-3 = eGFR (kidney function)
--    14959-1 = Urine albumin/creatinine ratio (kidney damage)
SELECT CODE, DESCRIPTION, UNITS, COUNT(*) AS results,
       MIN(DATE) AS first_result, MAX(DATE) AS last_result
FROM raw_observations
WHERE CODE IN ('4548-4', '33914-3', '14959-1')
GROUP BY CODE, DESCRIPTION, UNITS;

-- 5. Which eye exam procedures exist?
SELECT CODE, DESCRIPTION, COUNT(*) AS procedures
FROM raw_procedures
WHERE DESCRIPTION LIKE '%retina%' OR DESCRIPTION LIKE '%eye%'
   OR DESCRIPTION LIKE '%ophthalm%'
GROUP BY CODE, DESCRIPTION
ORDER BY procedures DESC;

-- 6. What is the latest date in the data? (this is the "data extract date")
SELECT MAX(START) AS latest_encounter FROM raw_encounters;
