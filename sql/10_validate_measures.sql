-- =====================================================================
-- 10_validate_measures.sql
-- Purpose : Validate the care-gap flags (proposal: "validate SQL cohort
--           logic and care-gap flags against known Synthea patient
--           records").
--
-- Method 1: Independent recalculation. Each numerator is recalculated
--           straight from the RAW tables (a separate code path) and
--           compared to the flags in patient_care_gaps.
--           Expected result: 0 mismatches for every measure.
-- Method 2: Manual chart review. Pull the full raw record for a few
--           patients and confirm their flags by eye.
-- =====================================================================

USE capstone_diabetes_db;

-- ---------------------------------------------------------------------
-- Method 1: independent recalculation from raw data
-- ---------------------------------------------------------------------
WITH raw_check AS (
  SELECT g.patient_id,
         g.a1c_tested, g.eye_exam_done, g.kidney_eval_done,
         EXISTS (SELECT 1 FROM raw_observations r
                 WHERE r.PATIENT = g.patient_id AND r.CODE = '4548-4'
                   AND LEFT(r.DATE, 4) = '2025')                          AS raw_a1c,
         EXISTS (SELECT 1 FROM raw_procedures r
                 WHERE r.PATIENT = g.patient_id
                   AND r.CODE IN ('722161008', '700070005')
                   AND LEFT(r.START, 4) = '2025')                         AS raw_eye,
         (EXISTS (SELECT 1 FROM raw_observations r
                  WHERE r.PATIENT = g.patient_id AND r.CODE = '33914-3'
                    AND LEFT(r.DATE, 4) = '2025')
          AND EXISTS (SELECT 1 FROM raw_observations r
                  WHERE r.PATIENT = g.patient_id AND r.CODE = '14959-1'
                    AND LEFT(r.DATE, 4) = '2025'))                        AS raw_kidney
  FROM patient_care_gaps g
)
SELECT COUNT(*)                          AS patients_checked,
       SUM(a1c_tested       <> raw_a1c)    AS a1c_mismatches,
       SUM(eye_exam_done    <> raw_eye)    AS eye_mismatches,
       SUM(kidney_eval_done <> raw_kidney) AS kidney_mismatches
FROM raw_check;

-- Independent check of the cohort size, also from raw tables
SELECT COUNT(DISTINCT p.Id) AS raw_cohort_count
FROM raw_patients p
JOIN raw_conditions c ON c.PATIENT = p.Id
WHERE c.CODE IN (SELECT code FROM ref_value_set WHERE value_set = 'DIABETES')
  AND c.START <= '2025-12-31'
  AND TIMESTAMPDIFF(YEAR, STR_TO_DATE(p.BIRTHDATE, '%Y-%m-%d'), '2025-12-31') BETWEEN 18 AND 75
  AND (TRIM(p.DEATHDATE) = '' OR p.DEATHDATE > '2025-12-31')
  AND EXISTS (SELECT 1 FROM raw_encounters e
              WHERE e.PATIENT = p.Id AND LEFT(e.START, 4) = '2025');
-- This number should equal: SELECT COUNT(*) FROM cohort_diabetes;
SELECT COUNT(*) AS cohort_table_count FROM cohort_diabetes;

-- ---------------------------------------------------------------------
-- Method 2: manual chart review
-- Step 1: pick 3 patients with gaps and 2 without
-- ---------------------------------------------------------------------
(SELECT patient_id, open_screening_gaps, a1c_tested, eye_exam_done, kidney_eval_done
 FROM patient_care_gaps WHERE open_screening_gaps > 0 ORDER BY patient_id LIMIT 3)
UNION ALL
(SELECT patient_id, open_screening_gaps, a1c_tested, eye_exam_done, kidney_eval_done
 FROM patient_care_gaps WHERE open_screening_gaps = 0 ORDER BY patient_id LIMIT 2);

-- Step 2: paste one patient_id from above between the quotes and run
--         these two queries. Compare what you see to the flags.
SET @check_patient = 'PASTE-PATIENT-ID-HERE';

SELECT DATE, CODE, DESCRIPTION, VALUE, UNITS
FROM raw_observations
WHERE PATIENT = @check_patient
  AND CODE IN ('4548-4', '33914-3', '14959-1')
  AND LEFT(DATE, 4) = '2025'
ORDER BY DATE;

SELECT START, CODE, DESCRIPTION
FROM raw_procedures
WHERE PATIENT = @check_patient
  AND CODE IN ('722161008', '700070005')
  AND LEFT(START, 4) = '2025';
