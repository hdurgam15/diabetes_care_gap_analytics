-- =====================================================================
-- 04_create_clean_schema.sql
-- Purpose : Create the CLEAN relational schema (the analytics model).
--
-- Design (standard healthcare data modeling conventions):
--   Dimension tables (who / where) : dim_patient, dim_organization, dim_provider
--   Fact tables (what happened)    : fact_encounter, fact_condition,
--                                    fact_observation, fact_procedure
--   Reference table (code lists)   : ref_value_set
--
--   * Proper data types (DATE, DATETIME, DECIMAL) instead of text
--   * Primary keys on every table, foreign keys between tables
--   * Indexes on the columns used for joins and filters
--   * Direct identifiers (SSN, driver's license, passport) are NOT carried
--     into the clean layer (data minimization / governance)
-- =====================================================================

USE capstone_diabetes_db;

SET FOREIGN_KEY_CHECKS = 0;
DROP TABLE IF EXISTS fact_procedure;
DROP TABLE IF EXISTS fact_observation;
DROP TABLE IF EXISTS fact_condition;
DROP TABLE IF EXISTS fact_encounter;
DROP TABLE IF EXISTS dim_provider;
DROP TABLE IF EXISTS dim_organization;
DROP TABLE IF EXISTS dim_patient;
DROP TABLE IF EXISTS ref_value_set;
SET FOREIGN_KEY_CHECKS = 1;

-- ---------------------------------------------------------------------
-- Dimensions
-- ---------------------------------------------------------------------
CREATE TABLE dim_patient (
  patient_id   VARCHAR(64)  NOT NULL,
  first_name   VARCHAR(100),
  last_name    VARCHAR(100),
  birth_date   DATE         NOT NULL,
  death_date   DATE         NULL,
  gender       CHAR(1),
  race         VARCHAR(50),
  ethnicity    VARCHAR(50),
  city         VARCHAR(100),
  county       VARCHAR(100),
  zip          VARCHAR(16),
  PRIMARY KEY (patient_id)
);

CREATE TABLE dim_organization (
  organization_id VARCHAR(64) NOT NULL,
  org_name        VARCHAR(255),
  city            VARCHAR(100),
  zip             VARCHAR(16),
  PRIMARY KEY (organization_id)
);

CREATE TABLE dim_provider (
  provider_id     VARCHAR(64) NOT NULL,
  organization_id VARCHAR(64),
  provider_name   VARCHAR(255),
  gender          CHAR(1),
  specialty       VARCHAR(100),
  PRIMARY KEY (provider_id),
  KEY idx_provider_org (organization_id),
  CONSTRAINT fk_provider_org FOREIGN KEY (organization_id)
    REFERENCES dim_organization (organization_id)
);

-- ---------------------------------------------------------------------
-- Facts
-- ---------------------------------------------------------------------
CREATE TABLE fact_encounter (
  encounter_id     VARCHAR(64) NOT NULL,
  patient_id       VARCHAR(64) NOT NULL,
  organization_id  VARCHAR(64),
  provider_id      VARCHAR(64),
  encounter_class  VARCHAR(32),
  encounter_code   VARCHAR(32),
  encounter_desc   VARCHAR(255),
  start_ts         DATETIME    NOT NULL,
  stop_ts          DATETIME    NULL,
  total_claim_cost DECIMAL(12,2),
  PRIMARY KEY (encounter_id),
  KEY idx_enc_patient_start (patient_id, start_ts),
  KEY idx_enc_provider (provider_id),
  CONSTRAINT fk_enc_patient  FOREIGN KEY (patient_id)      REFERENCES dim_patient (patient_id),
  CONSTRAINT fk_enc_org      FOREIGN KEY (organization_id) REFERENCES dim_organization (organization_id),
  CONSTRAINT fk_enc_provider FOREIGN KEY (provider_id)     REFERENCES dim_provider (provider_id)
);

CREATE TABLE fact_condition (
  condition_id   INT AUTO_INCREMENT,
  patient_id     VARCHAR(64) NOT NULL,
  encounter_id   VARCHAR(64),
  code_system    VARCHAR(32),
  condition_code VARCHAR(32) NOT NULL,
  condition_desc VARCHAR(255),
  onset_date     DATE        NOT NULL,
  resolved_date  DATE        NULL,          -- NULL = still active
  PRIMARY KEY (condition_id),
  KEY idx_cond_patient (patient_id),
  KEY idx_cond_code (condition_code),
  CONSTRAINT fk_cond_patient FOREIGN KEY (patient_id) REFERENCES dim_patient (patient_id)
);

-- Only measure-relevant lab codes are kept (see ref_value_set).
CREATE TABLE fact_observation (
  observation_id INT AUTO_INCREMENT,
  patient_id     VARCHAR(64) NOT NULL,
  encounter_id   VARCHAR(64),
  obs_ts         DATETIME    NOT NULL,
  loinc_code     VARCHAR(32) NOT NULL,
  obs_desc       VARCHAR(255),
  value_num      DECIMAL(10,2),             -- NULL if the value failed validation
  is_value_valid TINYINT     NOT NULL,      -- 1 = usable value, 0 = implausible
  units          VARCHAR(64),
  PRIMARY KEY (observation_id),
  KEY idx_obs_patient_code_ts (patient_id, loinc_code, obs_ts),
  CONSTRAINT fk_obs_patient FOREIGN KEY (patient_id) REFERENCES dim_patient (patient_id)
);

CREATE TABLE fact_procedure (
  procedure_id   INT AUTO_INCREMENT,
  patient_id     VARCHAR(64) NOT NULL,
  encounter_id   VARCHAR(64),
  procedure_ts   DATETIME    NOT NULL,
  code_system    VARCHAR(32),
  procedure_code VARCHAR(32) NOT NULL,
  procedure_desc VARCHAR(255),
  base_cost      DECIMAL(12,2),
  PRIMARY KEY (procedure_id),
  KEY idx_proc_patient_code_ts (patient_id, procedure_code, procedure_ts),
  CONSTRAINT fk_proc_patient FOREIGN KEY (patient_id) REFERENCES dim_patient (patient_id)
);

-- ---------------------------------------------------------------------
-- Reference: value sets (the code lists that define each measure).
-- Keeping codes in a table, instead of hard-coding them in every query,
-- mirrors how HEDIS/eCQM value sets are managed in real quality reporting.
-- ---------------------------------------------------------------------
CREATE TABLE ref_value_set (
  value_set   VARCHAR(50)  NOT NULL,
  code_system VARCHAR(20)  NOT NULL,
  code        VARCHAR(32)  NOT NULL,
  description VARCHAR(255),
  PRIMARY KEY (value_set, code)
);

INSERT INTO ref_value_set (value_set, code_system, code, description) VALUES
-- Diabetes diagnoses (denominator). Prediabetes is intentionally excluded.
('DIABETES', 'SNOMED-CT', '44054006',        'Diabetes mellitus type 2 (disorder)'),
('DIABETES', 'SNOMED-CT', '127013003',       'Disorder of kidney due to diabetes mellitus (disorder)'),
('DIABETES', 'SNOMED-CT', '90781000119102',  'Microalbuminuria due to type 2 diabetes mellitus (disorder)'),
('DIABETES', 'SNOMED-CT', '157141000119108', 'Proteinuria due to type 2 diabetes mellitus (disorder)'),
('DIABETES', 'SNOMED-CT', '368581000119106', 'Neuropathy due to type 2 diabetes mellitus (disorder)'),
('DIABETES', 'SNOMED-CT', '422034002',       'Retinopathy due to type 2 diabetes mellitus (disorder)'),
('DIABETES', 'SNOMED-CT', '1551000119108',   'Nonproliferative diabetic retinopathy due to type II diabetes mellitus (disorder)'),
('DIABETES', 'SNOMED-CT', '1501000119109',   'Proliferative diabetic retinopathy due to type II diabetes mellitus (disorder)'),
('DIABETES', 'SNOMED-CT', '97331000119101',  'Macular edema and retinopathy due to type 2 diabetes mellitus (disorder)'),
('DIABETES', 'SNOMED-CT', '60951000119105',  'Blindness due to type 2 diabetes mellitus (disorder)'),
('DIABETES', 'SNOMED-CT', '427089005',       'Diabetes mellitus due to cystic fibrosis (disorder)'),
('DIABETES', 'SNOMED-CT', '73211009',        'Diabetes mellitus (disorder)'),
('DIABETES', 'SNOMED-CT', '46635009',        'Diabetes mellitus type 1 (disorder)'),
-- Lab tests (numerators)
('HBA1C',    'LOINC',     '4548-4',          'Hemoglobin A1c/Hemoglobin.total in Blood'),
('EGFR',     'LOINC',     '33914-3',         'Glomerular filtration rate (eGFR), creatinine-based'),
('UACR',     'LOINC',     '14959-1',         'Microalbumin/Creatinine [Mass Ratio] in Urine'),
-- Eye exam (numerator)
('EYE_EXAM', 'SNOMED-CT', '722161008',       'Diabetic retinal eye exam (procedure)'),
('EYE_EXAM', 'SNOMED-CT', '700070005',       'Optical coherence tomography of retina (procedure)');
