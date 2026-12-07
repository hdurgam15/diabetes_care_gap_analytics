-- =====================================================================
-- 02_load_raw_data.sql
-- Purpose : Load the Synthea CSV files into the raw tables.
--
-- BEFORE YOU RUN:
--   1. Run  etl/prepare_source_files.py  first. It creates the folder
--      C:/SYNTHEA_CAPSTONE/output/csv_capstone/  that this script reads.
--   2. In Workbench: Edit > Preferences > SQL Editor > set
--      "DBMS connection read time out" to 1200, then restart Workbench.
--      (Large files can take a few minutes to load.)
--
-- Notes on the options used:
--   OPTIONALLY ENCLOSED BY '"'  -> some descriptions contain commas and are
--                                  wrapped in quotes in the CSV.
--   IGNORE 1 LINES              -> skip the header row.
--   TRIM(TRAILING '\r' ...)     -> Windows line endings add a hidden \r to
--                                  the last column; this removes it.
-- =====================================================================

USE capstone_diabetes_db;

-- ---------------------------------------------------------------------
-- patients.csv
-- ---------------------------------------------------------------------
TRUNCATE TABLE raw_patients;
LOAD DATA INFILE 'C:/SYNTHEA_CAPSTONE/output/csv_capstone/patients.csv'
INTO TABLE raw_patients
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(Id, BIRTHDATE, DEATHDATE, SSN, DRIVERS, PASSPORT, PREFIX, FIRST, MIDDLE, LAST, SUFFIX, MAIDEN, MARITAL, RACE, ETHNICITY, GENDER, BIRTHPLACE, ADDRESS, CITY, STATE, COUNTY, FIPS, ZIP, LAT, LON, HEALTHCARE_EXPENSES, HEALTHCARE_COVERAGE, @last_col)
SET INCOME = TRIM(TRAILING '\r' FROM @last_col);

-- ---------------------------------------------------------------------
-- organizations.csv
-- ---------------------------------------------------------------------
TRUNCATE TABLE raw_organizations;
LOAD DATA INFILE 'C:/SYNTHEA_CAPSTONE/output/csv_capstone/organizations.csv'
INTO TABLE raw_organizations
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(Id, NAME, ADDRESS, CITY, STATE, ZIP, LAT, LON, PHONE, REVENUE, @last_col)
SET UTILIZATION = TRIM(TRAILING '\r' FROM @last_col);

-- ---------------------------------------------------------------------
-- providers.csv
-- ---------------------------------------------------------------------
TRUNCATE TABLE raw_providers;
LOAD DATA INFILE 'C:/SYNTHEA_CAPSTONE/output/csv_capstone/providers.csv'
INTO TABLE raw_providers
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(Id, ORGANIZATION, NAME, GENDER, SPECIALITY, ADDRESS, CITY, STATE, ZIP, LAT, LON, ENCOUNTERS, @last_col)
SET PROCEDURES = TRIM(TRAILING '\r' FROM @last_col);

-- ---------------------------------------------------------------------
-- encounters.csv
-- ---------------------------------------------------------------------
TRUNCATE TABLE raw_encounters;
LOAD DATA INFILE 'C:/SYNTHEA_CAPSTONE/output/csv_capstone/encounters.csv'
INTO TABLE raw_encounters
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(Id, START, STOP, PATIENT, ORGANIZATION, PROVIDER, PAYER, ENCOUNTERCLASS, CODE, DESCRIPTION, BASE_ENCOUNTER_COST, TOTAL_CLAIM_COST, PAYER_COVERAGE, REASONCODE, @last_col)
SET REASONDESCRIPTION = TRIM(TRAILING '\r' FROM @last_col);

-- ---------------------------------------------------------------------
-- conditions.csv
-- ---------------------------------------------------------------------
TRUNCATE TABLE raw_conditions;
LOAD DATA INFILE 'C:/SYNTHEA_CAPSTONE/output/csv_capstone/conditions.csv'
INTO TABLE raw_conditions
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(START, STOP, PATIENT, ENCOUNTER, SYSTEM, CODE, @last_col)
SET DESCRIPTION = TRIM(TRAILING '\r' FROM @last_col);

-- ---------------------------------------------------------------------
-- procedures.csv
-- ---------------------------------------------------------------------
TRUNCATE TABLE raw_procedures;
LOAD DATA INFILE 'C:/SYNTHEA_CAPSTONE/output/csv_capstone/procedures.csv'
INTO TABLE raw_procedures
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(START, STOP, PATIENT, ENCOUNTER, SYSTEM, CODE, DESCRIPTION, BASE_COST, REASONCODE, @last_col)
SET REASONDESCRIPTION = TRIM(TRAILING '\r' FROM @last_col);

-- ---------------------------------------------------------------------
-- observations.csv
-- ---------------------------------------------------------------------
TRUNCATE TABLE raw_observations;
LOAD DATA INFILE 'C:/SYNTHEA_CAPSTONE/output/csv_capstone/observations.csv'
INTO TABLE raw_observations
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(DATE, PATIENT, ENCOUNTER, CATEGORY, CODE, DESCRIPTION, VALUE, UNITS, @last_col)
SET TYPE = TRIM(TRAILING '\r' FROM @last_col);

-- ---------------------------------------------------------------------
-- Add indexes to the raw ID columns so the quality checks and the
-- transform step (scripts 05 and 06) run quickly.
-- ---------------------------------------------------------------------
ALTER TABLE raw_patients      ADD INDEX IF NOT EXISTS idx_raw_pat_id (Id);
ALTER TABLE raw_organizations ADD INDEX IF NOT EXISTS idx_raw_org_id (Id);
ALTER TABLE raw_providers     ADD INDEX IF NOT EXISTS idx_raw_prov_id (Id);
ALTER TABLE raw_encounters    ADD INDEX IF NOT EXISTS idx_raw_enc_id (Id), ADD INDEX IF NOT EXISTS idx_raw_enc_pat (PATIENT);
ALTER TABLE raw_observations  ADD INDEX IF NOT EXISTS idx_raw_obs_code_pat (CODE, PATIENT);
ALTER TABLE raw_procedures    ADD INDEX IF NOT EXISTS idx_raw_proc_code_pat (CODE, PATIENT);
ALTER TABLE raw_conditions    ADD INDEX IF NOT EXISTS idx_raw_cond_code_pat (CODE, PATIENT);

-- ---------------------------------------------------------------------
-- Check: how many rows were loaded into each table?
-- ---------------------------------------------------------------------
SELECT 'raw_patients'      AS table_name, COUNT(*) AS row_count FROM raw_patients
UNION ALL SELECT 'raw_organizations', COUNT(*) FROM raw_organizations
UNION ALL SELECT 'raw_providers',     COUNT(*) FROM raw_providers
UNION ALL SELECT 'raw_encounters',    COUNT(*) FROM raw_encounters
UNION ALL SELECT 'raw_conditions',    COUNT(*) FROM raw_conditions
UNION ALL SELECT 'raw_procedures',    COUNT(*) FROM raw_procedures
UNION ALL SELECT 'raw_observations',  COUNT(*) FROM raw_observations;
