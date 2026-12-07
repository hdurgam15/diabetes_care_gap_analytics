-- =====================================================================
-- 06_transform_load_clean.sql
-- Purpose : ETL step. Move data from the raw tables into the clean schema,
--           applying the handling rules logged in script 05:
--             * text dates/timestamps  -> DATE / DATETIME
--             * blank strings          -> NULL
--             * duplicates             -> one row kept
--             * orphan records         -> excluded
--             * unknown provider/org   -> NULL
--             * non-numeric/implausible lab values -> excluded
--           Timestamps are stored in UTC, as provided by Synthea.
--
-- Run time: a few minutes (most of it is the observations table).
-- =====================================================================

USE capstone_diabetes_db;

SET FOREIGN_KEY_CHECKS = 0;
TRUNCATE TABLE fact_procedure;
TRUNCATE TABLE fact_observation;
TRUNCATE TABLE fact_condition;
TRUNCATE TABLE fact_encounter;
TRUNCATE TABLE dim_provider;
TRUNCATE TABLE dim_organization;
TRUNCATE TABLE dim_patient;
SET FOREIGN_KEY_CHECKS = 1;

-- ---------------------------------------------------------------------
-- dim_patient
-- ---------------------------------------------------------------------
INSERT INTO dim_patient
  (patient_id, first_name, last_name, birth_date, death_date,
   gender, race, ethnicity, city, county, zip)
SELECT Id,
       REGEXP_REPLACE(FIRST, '[0-9]+', ''),            -- strip Synthea digits
       REGEXP_REPLACE(LAST,  '[0-9]+', ''),
       STR_TO_DATE(BIRTHDATE, '%Y-%m-%d'),
       STR_TO_DATE(NULLIF(TRIM(DEATHDATE), ''), '%Y-%m-%d'),
       NULLIF(TRIM(GENDER), ''),
       NULLIF(TRIM(RACE), ''),
       NULLIF(TRIM(ETHNICITY), ''),
       NULLIF(TRIM(CITY), ''),
       NULLIF(TRIM(COUNTY), ''),
       NULLIF(TRIM(ZIP), '')
FROM (SELECT r.*, ROW_NUMBER() OVER (PARTITION BY Id ORDER BY Id) AS rn
      FROM raw_patients r) x
WHERE rn = 1;                                          -- dedup

-- ---------------------------------------------------------------------
-- dim_organization
-- ---------------------------------------------------------------------
INSERT INTO dim_organization (organization_id, org_name, city, zip)
SELECT Id, NAME, NULLIF(TRIM(CITY), ''), NULLIF(TRIM(ZIP), '')
FROM (SELECT r.*, ROW_NUMBER() OVER (PARTITION BY Id ORDER BY Id) AS rn
      FROM raw_organizations r) x
WHERE rn = 1;

-- ---------------------------------------------------------------------
-- dim_provider (unknown organization -> NULL)
-- ---------------------------------------------------------------------
INSERT INTO dim_provider (provider_id, organization_id, provider_name, gender, specialty)
SELECT x.Id,
       o.organization_id,
       REGEXP_REPLACE(x.NAME, '[0-9]+', ''),
       NULLIF(TRIM(x.GENDER), ''),
       NULLIF(TRIM(x.SPECIALITY), '')
FROM (SELECT r.*, ROW_NUMBER() OVER (PARTITION BY Id ORDER BY Id) AS rn
      FROM raw_providers r) x
LEFT JOIN dim_organization o ON o.organization_id = x.ORGANIZATION
WHERE x.rn = 1;

-- ---------------------------------------------------------------------
-- fact_encounter
--   * orphan encounters (unknown patient) excluded by the INNER JOIN
--   * unknown provider/organization -> NULL via LEFT JOIN
--   * unparseable START excluded; STOP before START -> NULL
-- ---------------------------------------------------------------------
INSERT INTO fact_encounter
  (encounter_id, patient_id, organization_id, provider_id, encounter_class,
   encounter_code, encounter_desc, start_ts, stop_ts, total_claim_cost)
SELECT x.Id,
       x.PATIENT,
       o.organization_id,
       pr.provider_id,
       NULLIF(TRIM(x.ENCOUNTERCLASS), ''),
       NULLIF(TRIM(x.CODE), ''),
       NULLIF(TRIM(x.DESCRIPTION), ''),
       x.start_ts,
       CASE WHEN x.stop_ts >= x.start_ts THEN x.stop_ts END,
       CAST(NULLIF(TRIM(x.TOTAL_CLAIM_COST), '') AS DECIMAL(12,2))
FROM (SELECT r.*,
             STR_TO_DATE(r.START, '%Y-%m-%dT%H:%i:%sZ') AS start_ts,
             STR_TO_DATE(NULLIF(TRIM(r.STOP), ''), '%Y-%m-%dT%H:%i:%sZ') AS stop_ts,
             ROW_NUMBER() OVER (PARTITION BY r.Id ORDER BY r.START) AS rn
      FROM raw_encounters r) x
JOIN dim_patient p           ON p.patient_id       = x.PATIENT
LEFT JOIN dim_organization o ON o.organization_id  = x.ORGANIZATION
LEFT JOIN dim_provider pr    ON pr.provider_id     = x.PROVIDER
WHERE x.rn = 1
  AND x.start_ts IS NOT NULL;

-- ---------------------------------------------------------------------
-- fact_condition (all diagnoses; dedup on patient+encounter+code+date)
-- ---------------------------------------------------------------------
INSERT INTO fact_condition
  (patient_id, encounter_id, code_system, condition_code, condition_desc,
   onset_date, resolved_date)
SELECT x.PATIENT,
       NULLIF(TRIM(x.ENCOUNTER), ''),
       x.SYSTEM,
       x.CODE,
       x.DESCRIPTION,
       STR_TO_DATE(x.START, '%Y-%m-%d'),
       STR_TO_DATE(NULLIF(TRIM(x.STOP), ''), '%Y-%m-%d')
FROM (SELECT r.*,
             ROW_NUMBER() OVER (PARTITION BY r.PATIENT, r.ENCOUNTER, r.CODE, r.START
                                ORDER BY r.START) AS rn
      FROM raw_conditions r) x
JOIN dim_patient p ON p.patient_id = x.PATIENT
WHERE x.rn = 1
  AND STR_TO_DATE(x.START, '%Y-%m-%d') IS NOT NULL;

-- ---------------------------------------------------------------------
-- fact_observation
--   * only the measure labs (A1C, eGFR, urine albumin/creatinine)
--   * non-numeric values excluded
--   * A1C outside 3-20%: row KEPT (the test was performed) but the value
--     is set to NULL and is_value_valid = 0 (not used for control)
--   * duplicates (same patient+code+timestamp): keep the LOWER value
--   * eGFR units standardized to mL/min/1.73m2
-- ---------------------------------------------------------------------
INSERT INTO fact_observation
  (patient_id, encounter_id, obs_ts, loinc_code, obs_desc, value_num,
   is_value_valid, units)
SELECT x.PATIENT,
       NULLIF(TRIM(x.ENCOUNTER), ''),
       x.obs_ts,
       x.CODE,
       x.DESCRIPTION,
       CASE WHEN x.is_valid = 1 THEN x.value_dec END,
       x.is_valid,
       CASE WHEN x.CODE = '33914-3' THEN 'mL/min/1.73m2'
            ELSE NULLIF(TRIM(x.UNITS), '') END
FROM (SELECT r.*,
             STR_TO_DATE(r.DATE, '%Y-%m-%dT%H:%i:%sZ') AS obs_ts,
             CAST(r.VALUE AS DECIMAL(10,2))           AS value_dec,
             CASE WHEN r.CODE = '4548-4'
                   AND CAST(r.VALUE AS DECIMAL(10,2)) NOT BETWEEN 3 AND 20
                  THEN 0 ELSE 1 END                  AS is_valid,
             ROW_NUMBER() OVER (PARTITION BY r.PATIENT, r.CODE, r.DATE
                                ORDER BY CAST(r.VALUE AS DECIMAL(10,2)) ASC) AS rn
      FROM raw_observations r
      WHERE r.CODE IN (SELECT code FROM ref_value_set
                       WHERE value_set IN ('HBA1C', 'EGFR', 'UACR'))
        AND TRIM(r.VALUE) REGEXP '^-?[0-9]+(\\.[0-9]+)?$') x
JOIN dim_patient p ON p.patient_id = x.PATIENT
WHERE x.rn = 1
  AND x.obs_ts IS NOT NULL;

-- ---------------------------------------------------------------------
-- fact_procedure (only the eye exam procedures used by the measures)
-- ---------------------------------------------------------------------
INSERT INTO fact_procedure
  (patient_id, encounter_id, procedure_ts, code_system, procedure_code,
   procedure_desc, base_cost)
SELECT x.PATIENT,
       NULLIF(TRIM(x.ENCOUNTER), ''),
       x.proc_ts,
       x.SYSTEM,
       x.CODE,
       x.DESCRIPTION,
       CAST(NULLIF(TRIM(x.BASE_COST), '') AS DECIMAL(12,2))
FROM (SELECT r.*,
             STR_TO_DATE(r.START, '%Y-%m-%dT%H:%i:%sZ') AS proc_ts,
             ROW_NUMBER() OVER (PARTITION BY r.PATIENT, r.CODE, r.START ORDER BY r.START) AS rn
      FROM raw_procedures r
      WHERE r.CODE IN (SELECT code FROM ref_value_set WHERE value_set = 'EYE_EXAM')) x
JOIN dim_patient p ON p.patient_id = x.PATIENT
WHERE x.rn = 1
  AND x.proc_ts IS NOT NULL;

-- ---------------------------------------------------------------------
-- Check: raw vs clean row counts (source-to-target reconciliation)
-- ---------------------------------------------------------------------
SELECT 'patients'      AS entity, (SELECT COUNT(*) FROM raw_patients)      AS raw_rows, (SELECT COUNT(*) FROM dim_patient)      AS clean_rows
UNION ALL SELECT 'organizations', (SELECT COUNT(*) FROM raw_organizations), (SELECT COUNT(*) FROM dim_organization)
UNION ALL SELECT 'providers',     (SELECT COUNT(*) FROM raw_providers),     (SELECT COUNT(*) FROM dim_provider)
UNION ALL SELECT 'encounters',    (SELECT COUNT(*) FROM raw_encounters),    (SELECT COUNT(*) FROM fact_encounter)
UNION ALL SELECT 'conditions',    (SELECT COUNT(*) FROM raw_conditions),    (SELECT COUNT(*) FROM fact_condition)
UNION ALL SELECT 'measure labs (A1C/eGFR/uACR)',
                 (SELECT COUNT(*) FROM raw_observations WHERE CODE IN ('4548-4','33914-3','14959-1')),
                 (SELECT COUNT(*) FROM fact_observation)
UNION ALL SELECT 'eye exam procedures',
                 (SELECT COUNT(*) FROM raw_procedures WHERE CODE IN ('722161008','700070005')),
                 (SELECT COUNT(*) FROM fact_procedure);
