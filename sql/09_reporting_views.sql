-- =====================================================================
-- 09_reporting_views.sql
-- Purpose : Reporting layer. Views that the Power BI dashboard, the
--           statistical analysis and the CDSS web application read from.
--
--   v_patient_gap_list        one row per cohort patient, with names  (dashboard, drill-down)
--   v_measure_summary         overall rate for each measure           (dashboard KPI cards)
--   v_compliance_by_clinic    measure rates per clinic                (dashboard, chi-square)
--   v_compliance_by_provider  measure rates per provider              (dashboard)
--   v_cdss_patient_summary    latest care dates per diabetic patient  (CDSS web app)
-- =====================================================================

USE capstone_diabetes_db;

-- ---------------------------------------------------------------------
-- Patient-level gap list
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_patient_gap_list AS
SELECT g.patient_id,
       CONCAT(p.first_name, ' ', p.last_name) AS patient_name,
       g.age_group, g.gender,
       c.encounters_in_period,
       CASE WHEN c.encounters_in_period <= 2  THEN '1-2 visits'
            WHEN c.encounters_in_period <= 5  THEN '3-5 visits'
            WHEN c.encounters_in_period <= 10 THEN '6-10 visits'
            ELSE '11+ visits' END             AS visit_pattern,
       g.attributed_provider_id               AS provider_id,
       pr.provider_name,
       g.attributed_org_id                    AS organization_id,
       o.org_name                             AS clinic_name,
       o.city                                 AS clinic_city,
       g.a1c_tests_in_period, g.last_a1c_date, g.last_a1c_value,
       g.a1c_tested, g.a1c_poor_control,
       g.last_eye_exam_date, g.eye_exam_done,
       g.last_egfr_date, g.last_uacr_date, g.kidney_eval_done,
       g.gap_a1c_test, g.gap_eye_exam, g.gap_kidney_eval,
       g.open_screening_gaps, g.any_screening_gap
FROM patient_care_gaps g
JOIN cohort_diabetes c       ON c.patient_id = g.patient_id
JOIN dim_patient p           ON p.patient_id = g.patient_id
LEFT JOIN dim_provider pr    ON pr.provider_id = g.attributed_provider_id
LEFT JOIN dim_organization o ON o.organization_id = g.attributed_org_id;

-- ---------------------------------------------------------------------
-- Overall measure summary (one row per measure)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_measure_summary AS
SELECT 'M1' AS measure_id, 'A1C testing' AS measure_name, 'Higher is better' AS direction,
       COUNT(*) AS denominator, SUM(a1c_tested) AS numerator,
       ROUND(100 * AVG(a1c_tested), 1) AS rate_pct
FROM patient_care_gaps
UNION ALL
SELECT 'M2', 'A1C poor control (>9% or untested)', 'Lower is better',
       COUNT(*), SUM(a1c_poor_control), ROUND(100 * AVG(a1c_poor_control), 1)
FROM patient_care_gaps
UNION ALL
SELECT 'M3', 'Retinal eye exam', 'Higher is better',
       COUNT(*), SUM(eye_exam_done), ROUND(100 * AVG(eye_exam_done), 1)
FROM patient_care_gaps
UNION ALL
SELECT 'M4', 'Kidney health evaluation (eGFR + uACR)', 'Higher is better',
       COUNT(*), SUM(kidney_eval_done), ROUND(100 * AVG(kidney_eval_done), 1)
FROM patient_care_gaps;

-- ---------------------------------------------------------------------
-- Rates by clinic
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_compliance_by_clinic AS
SELECT g.attributed_org_id AS organization_id,
       o.org_name          AS clinic_name,
       o.city              AS clinic_city,
       COUNT(*)            AS patients,
       SUM(g.a1c_tested)        AS a1c_tested,
       SUM(g.a1c_poor_control)  AS a1c_poor_control,
       SUM(g.eye_exam_done)     AS eye_exam_done,
       SUM(g.kidney_eval_done)  AS kidney_eval_done,
       ROUND(100 * AVG(g.a1c_tested), 1)       AS pct_a1c_tested,
       ROUND(100 * AVG(g.a1c_poor_control), 1) AS pct_a1c_poor_control,
       ROUND(100 * AVG(g.eye_exam_done), 1)    AS pct_eye_exam,
       ROUND(100 * AVG(g.kidney_eval_done), 1) AS pct_kidney_eval
FROM patient_care_gaps g
LEFT JOIN dim_organization o ON o.organization_id = g.attributed_org_id
GROUP BY g.attributed_org_id, o.org_name, o.city;

-- ---------------------------------------------------------------------
-- Rates by provider
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_compliance_by_provider AS
SELECT g.attributed_provider_id AS provider_id,
       pr.provider_name,
       o.org_name               AS clinic_name,
       COUNT(*)                 AS patients,
       ROUND(100 * AVG(g.a1c_tested), 1)       AS pct_a1c_tested,
       ROUND(100 * AVG(g.a1c_poor_control), 1) AS pct_a1c_poor_control,
       ROUND(100 * AVG(g.eye_exam_done), 1)    AS pct_eye_exam,
       ROUND(100 * AVG(g.kidney_eval_done), 1) AS pct_kidney_eval
FROM patient_care_gaps g
LEFT JOIN dim_provider pr    ON pr.provider_id = g.attributed_provider_id
LEFT JOIN dim_organization o ON o.organization_id = pr.organization_id
GROUP BY g.attributed_provider_id, pr.provider_name, o.org_name;

-- ---------------------------------------------------------------------
-- CDSS summary: every LIVING patient with diabetes (any age), with the
-- most recent date of each recommended service up to the data extract
-- date. The web app applies the guideline rules to these dates.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_cdss_patient_summary AS
WITH diabetics AS (
  SELECT c.patient_id, MIN(c.onset_date) AS diabetes_onset_date
  FROM fact_condition c
  JOIN ref_value_set v ON v.value_set = 'DIABETES' AND v.code = c.condition_code
  GROUP BY c.patient_id
),
last_labs AS (
  SELECT o.patient_id, v.value_set, o.obs_ts, o.value_num,
         ROW_NUMBER() OVER (PARTITION BY o.patient_id, v.value_set ORDER BY o.obs_ts DESC) AS rn,
         ROW_NUMBER() OVER (PARTITION BY o.patient_id, v.value_set
                            ORDER BY o.value_num IS NULL, o.obs_ts DESC) AS rn_valid
  FROM fact_observation o
  JOIN ref_value_set v ON v.code = o.loinc_code AND v.value_set IN ('HBA1C','EGFR','UACR')
),
last_eye AS (
  SELECT patient_id, MAX(procedure_ts) AS last_eye_ts
  FROM fact_procedure
  GROUP BY patient_id
),
last_visit AS (
  SELECT patient_id, MAX(start_ts) AS last_visit_ts
  FROM fact_encounter
  GROUP BY patient_id
)
SELECT d.patient_id,
       CONCAT(p.first_name, ' ', p.last_name) AS patient_name,
       p.gender,
       p.birth_date,
       d.diabetes_onset_date,
       DATE(lv.last_visit_ts) AS last_visit_date,
       DATE(MAX(CASE WHEN l.value_set = 'HBA1C' AND l.rn = 1 THEN l.obs_ts END))    AS last_a1c_date,
       MAX(CASE WHEN l.value_set = 'HBA1C' AND l.rn_valid = 1 THEN l.value_num END)       AS last_a1c_value,
       DATE(MAX(CASE WHEN l.value_set = 'EGFR'  AND l.rn = 1 THEN l.obs_ts END))    AS last_egfr_date,
       MAX(CASE WHEN l.value_set = 'EGFR'  AND l.rn_valid = 1 THEN l.value_num END)       AS last_egfr_value,
       DATE(MAX(CASE WHEN l.value_set = 'UACR'  AND l.rn = 1 THEN l.obs_ts END))    AS last_uacr_date,
       MAX(CASE WHEN l.value_set = 'UACR'  AND l.rn_valid = 1 THEN l.value_num END)       AS last_uacr_value,
       DATE(e.last_eye_ts) AS last_eye_exam_date
FROM diabetics d
JOIN dim_patient p        ON p.patient_id = d.patient_id
LEFT JOIN last_labs l     ON l.patient_id = d.patient_id AND (l.rn = 1 OR l.rn_valid = 1)
LEFT JOIN last_eye e      ON e.patient_id = d.patient_id
LEFT JOIN last_visit lv   ON lv.patient_id = d.patient_id
WHERE p.death_date IS NULL
GROUP BY d.patient_id, p.first_name, p.last_name, p.gender, p.birth_date,
         d.diabetes_onset_date, lv.last_visit_ts, e.last_eye_ts;

-- ---------------------------------------------------------------------
-- Check
-- ---------------------------------------------------------------------
SELECT * FROM v_measure_summary;
SELECT * FROM v_compliance_by_clinic ORDER BY patients DESC LIMIT 15;
