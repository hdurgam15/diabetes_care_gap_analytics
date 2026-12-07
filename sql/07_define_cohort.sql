-- =====================================================================
-- 07_define_cohort.sql
-- Purpose : Define the measurement period and the diabetic cohort
--           (the DENOMINATOR for every quality measure), and attribute
--           each patient to one provider and one clinic (organization).
--
-- Cohort rules (adapted from the HEDIS "Comprehensive Diabetes Care"
-- eligible-population definition):
--   1. Has a diabetes diagnosis (DIABETES value set) with onset on or
--      before the end of the measurement period
--   2. Age 18-75 on the last day of the measurement period
--   3. Alive on the last day of the measurement period
--   4. At least one encounter during the measurement period
--      (shows the patient is actively using care)
--
-- Attribution rule:
--   The provider the patient saw most often during the period, counting
--   primary-care-type visits (wellness, ambulatory, outpatient) first.
--   Ties go to the most recent visit. The clinic is that provider's
--   organization.
-- =====================================================================

USE capstone_diabetes_db;

-- ---------------------------------------------------------------------
-- Measurement period (change the dates here to re-run for another year)
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS ref_measurement_period;
CREATE TABLE ref_measurement_period (
  period_start DATE NOT NULL,
  period_end   DATE NOT NULL
);
INSERT INTO ref_measurement_period VALUES ('2025-01-01', '2025-12-31');

-- ---------------------------------------------------------------------
-- Cohort
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS cohort_diabetes;
CREATE TABLE cohort_diabetes (
  patient_id               VARCHAR(64) NOT NULL PRIMARY KEY,
  age_at_period_end        INT,
  age_group                VARCHAR(10),
  gender                   CHAR(1),
  diabetes_onset_date      DATE,
  encounters_in_period     INT,
  attributed_provider_id   VARCHAR(64),
  attributed_org_id        VARCHAR(64)
);

INSERT INTO cohort_diabetes
WITH mp AS (
  SELECT period_start, period_end FROM ref_measurement_period
),
diabetics AS (                         -- rule 1
  SELECT c.patient_id, MIN(c.onset_date) AS diabetes_onset_date
  FROM fact_condition c
  JOIN ref_value_set v ON v.value_set = 'DIABETES' AND v.code = c.condition_code
  CROSS JOIN mp
  WHERE c.onset_date <= mp.period_end
  GROUP BY c.patient_id
),
eligible AS (                          -- rules 2 and 3
  SELECT d.patient_id, d.diabetes_onset_date, p.gender,
         TIMESTAMPDIFF(YEAR, p.birth_date, mp.period_end) AS age
  FROM diabetics d
  JOIN dim_patient p ON p.patient_id = d.patient_id
  CROSS JOIN mp
  WHERE TIMESTAMPDIFF(YEAR, p.birth_date, mp.period_end) BETWEEN 18 AND 75
    AND (p.death_date IS NULL OR p.death_date > mp.period_end)
),
period_encounters AS (                 -- rule 4 + attribution input
  SELECT e.patient_id, e.provider_id, e.start_ts,
         CASE WHEN e.encounter_class IN ('wellness', 'ambulatory', 'outpatient')
              THEN 1 ELSE 0 END AS is_primary_care
  FROM fact_encounter e
  JOIN eligible el ON el.patient_id = e.patient_id
  CROSS JOIN mp
  WHERE e.start_ts >= mp.period_start
    AND e.start_ts <  DATE_ADD(mp.period_end, INTERVAL 1 DAY)
),
provider_visits AS (
  SELECT patient_id, provider_id,
         MAX(is_primary_care) AS any_primary_care,
         COUNT(*)            AS visits,
         MAX(start_ts)       AS last_visit
  FROM period_encounters
  WHERE provider_id IS NOT NULL
  GROUP BY patient_id, provider_id
),
ranked_providers AS (
  SELECT pv.*,
         ROW_NUMBER() OVER (PARTITION BY patient_id
                            ORDER BY any_primary_care DESC, visits DESC, last_visit DESC) AS rn
  FROM provider_visits pv
),
encounter_counts AS (
  SELECT patient_id, COUNT(*) AS encounters_in_period
  FROM period_encounters
  GROUP BY patient_id
)
SELECT el.patient_id,
       el.age,
       CASE WHEN el.age < 45 THEN '18-44'
            WHEN el.age < 65 THEN '45-64'
            ELSE '65-75' END,
       el.gender,
       el.diabetes_onset_date,
       ec.encounters_in_period,
       rp.provider_id,
       pr.organization_id
FROM eligible el
JOIN encounter_counts ec      ON ec.patient_id = el.patient_id     -- rule 4
LEFT JOIN ranked_providers rp ON rp.patient_id = el.patient_id AND rp.rn = 1
LEFT JOIN dim_provider pr     ON pr.provider_id = rp.provider_id;

-- ---------------------------------------------------------------------
-- Check: cohort funnel (how many patients pass each rule)
-- ---------------------------------------------------------------------
SELECT '1. Any diabetes diagnosis (ever)' AS step,
       COUNT(DISTINCT c.patient_id) AS patients
FROM fact_condition c
JOIN ref_value_set v ON v.value_set = 'DIABETES' AND v.code = c.condition_code
UNION ALL
SELECT '2. Final cohort (age 18-75, alive, active in period)', COUNT(*)
FROM cohort_diabetes;

-- How many clinics and providers does the cohort spread across?
SELECT COUNT(DISTINCT attributed_provider_id) AS providers,
       COUNT(DISTINCT attributed_org_id)      AS clinics
FROM cohort_diabetes;
