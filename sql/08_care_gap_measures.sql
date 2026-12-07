-- =====================================================================
-- 08_care_gap_measures.sql
-- Purpose : Calculate the quality measures for every cohort patient and
--           flag their care gaps. Output = one row per patient.
--
-- Measures (all evaluated inside the measurement period), adapted from
-- HEDIS diabetes measures and the ADA Standards of Care:
--
--   M1  A1C testing          : at least one HbA1c result
--                              (ADA: at least twice a year)
--   M2  A1C poor control >9% : most recent VALID HbA1c > 9.0%, OR no valid
--                              HbA1c in the period (HEDIS glycemic status
--                              inverse measure: LOWER is better)
--   M3  Eye exam             : at least one retinal eye exam
--                              (HEDIS EED; ADA: retinal exam every 1-2 years)
--   M4  Kidney health eval.  : BOTH an eGFR AND a urine albumin-creatinine
--                              ratio (uACR) (HEDIS KED; ADA: at least yearly)
--
-- Gap flag = 1 means the patient is MISSING that recommended care.
-- =====================================================================

USE capstone_diabetes_db;

DROP TABLE IF EXISTS patient_care_gaps;
CREATE TABLE patient_care_gaps (
  patient_id             VARCHAR(64) NOT NULL PRIMARY KEY,
  attributed_provider_id VARCHAR(64),
  attributed_org_id      VARCHAR(64),
  age_group              VARCHAR(10),
  gender                 CHAR(1),
  -- M1 / M2
  a1c_tests_in_period    INT,
  last_a1c_date          DATE,
  last_a1c_value         DECIMAL(5,2),
  a1c_tested             TINYINT,
  a1c_poor_control       TINYINT,
  -- M3
  last_eye_exam_date     DATE,
  eye_exam_done          TINYINT,
  -- M4
  last_egfr_date         DATE,
  last_uacr_date         DATE,
  kidney_eval_done       TINYINT,
  -- Gap summary
  gap_a1c_test           TINYINT,
  gap_eye_exam           TINYINT,
  gap_kidney_eval        TINYINT,
  open_screening_gaps    TINYINT,   -- 0-3 (M1, M3, M4)
  any_screening_gap      TINYINT
);

INSERT INTO patient_care_gaps
WITH mp AS (
  SELECT period_start, DATE_ADD(period_end, INTERVAL 1 DAY) AS period_end_excl
  FROM ref_measurement_period
),
labs AS (                                   -- measure labs inside the period
  SELECT o.patient_id, v.value_set, o.obs_ts, o.value_num,
         -- most recent VALID value ranks first (invalid A1C values = NULL)
         ROW_NUMBER() OVER (PARTITION BY o.patient_id, v.value_set
                            ORDER BY o.value_num IS NULL, o.obs_ts DESC) AS rn_latest
  FROM fact_observation o
  JOIN cohort_diabetes c ON c.patient_id = o.patient_id
  JOIN ref_value_set v   ON v.code = o.loinc_code
                        AND v.value_set IN ('HBA1C', 'EGFR', 'UACR')
  CROSS JOIN mp
  WHERE o.obs_ts >= mp.period_start AND o.obs_ts < mp.period_end_excl
),
lab_summary AS (
  SELECT patient_id,
         SUM(value_set = 'HBA1C')                                   AS a1c_tests,
         MAX(CASE WHEN value_set = 'HBA1C' THEN obs_ts END)         AS last_a1c_ts,
         MAX(CASE WHEN value_set = 'HBA1C' AND rn_latest = 1
                  THEN value_num END)                               AS last_a1c_value,
         MAX(CASE WHEN value_set = 'EGFR' THEN obs_ts END)          AS last_egfr_ts,
         MAX(CASE WHEN value_set = 'UACR' THEN obs_ts END)          AS last_uacr_ts
  FROM labs
  GROUP BY patient_id
),
eye AS (                                    -- eye exams inside the period
  SELECT p.patient_id, MAX(p.procedure_ts) AS last_eye_ts
  FROM fact_procedure p
  JOIN cohort_diabetes c ON c.patient_id = p.patient_id
  JOIN ref_value_set v   ON v.value_set = 'EYE_EXAM' AND v.code = p.procedure_code
  CROSS JOIN mp
  WHERE p.procedure_ts >= mp.period_start AND p.procedure_ts < mp.period_end_excl
  GROUP BY p.patient_id
),
flags AS (
  SELECT c.patient_id, c.attributed_provider_id, c.attributed_org_id,
         c.age_group, c.gender,
         COALESCE(l.a1c_tests, 0)                                   AS a1c_tests,
         DATE(l.last_a1c_ts)                                        AS last_a1c_date,
         l.last_a1c_value,
         CASE WHEN l.a1c_tests > 0 THEN 1 ELSE 0 END                AS a1c_tested,
         CASE WHEN l.last_a1c_value IS NULL OR l.last_a1c_value > 9
              THEN 1 ELSE 0 END                                     AS a1c_poor_control,
         DATE(e.last_eye_ts)                                        AS last_eye_date,
         CASE WHEN e.last_eye_ts IS NOT NULL THEN 1 ELSE 0 END      AS eye_done,
         DATE(l.last_egfr_ts)                                       AS last_egfr_date,
         DATE(l.last_uacr_ts)                                       AS last_uacr_date,
         CASE WHEN l.last_egfr_ts IS NOT NULL AND l.last_uacr_ts IS NOT NULL
              THEN 1 ELSE 0 END                                     AS kidney_done
  FROM cohort_diabetes c
  LEFT JOIN lab_summary l ON l.patient_id = c.patient_id
  LEFT JOIN eye e         ON e.patient_id = c.patient_id
)
SELECT patient_id, attributed_provider_id, attributed_org_id, age_group, gender,
       a1c_tests, last_a1c_date, last_a1c_value, a1c_tested, a1c_poor_control,
       last_eye_date, eye_done,
       last_egfr_date, last_uacr_date, kidney_done,
       1 - a1c_tested, 1 - eye_done, 1 - kidney_done,
       (1 - a1c_tested) + (1 - eye_done) + (1 - kidney_done),
       CASE WHEN a1c_tested + eye_done + kidney_done < 3 THEN 1 ELSE 0 END
FROM flags;

-- ---------------------------------------------------------------------
-- Check: overall measure rates
-- ---------------------------------------------------------------------
SELECT COUNT(*)                                   AS cohort_patients,
       ROUND(100 * AVG(a1c_tested), 1)            AS pct_a1c_tested,
       ROUND(100 * AVG(a1c_poor_control), 1)      AS pct_a1c_poor_control,
       ROUND(100 * AVG(eye_exam_done), 1)         AS pct_eye_exam,
       ROUND(100 * AVG(kidney_eval_done), 1)      AS pct_kidney_eval,
       ROUND(100 * AVG(any_screening_gap), 1)     AS pct_with_any_gap
FROM patient_care_gaps;
