-- =====================================================================
-- 01_create_raw_tables.sql
-- Purpose : Create RAW (staging) tables that mirror the Synthea CSV files
--           exactly. Every column is text so the load never fails on a
--           bad value. Cleaning and data typing happen later (script 05).
-- Why     : Keeping an untouched raw layer means every transformation is
--           traceable back to the source (source-to-target mapping).
-- =====================================================================

USE capstone_diabetes_db;

DROP TABLE IF EXISTS raw_patients;
CREATE TABLE raw_patients (
  Id                  VARCHAR(64),
  BIRTHDATE           VARCHAR(32),
  DEATHDATE           VARCHAR(32),
  SSN                 VARCHAR(32),
  DRIVERS             VARCHAR(32),
  PASSPORT            VARCHAR(32),
  PREFIX              VARCHAR(16),
  FIRST               VARCHAR(100),
  MIDDLE              VARCHAR(100),
  LAST                VARCHAR(100),
  SUFFIX              VARCHAR(16),
  MAIDEN              VARCHAR(100),
  MARITAL             VARCHAR(8),
  RACE                VARCHAR(50),
  ETHNICITY           VARCHAR(50),
  GENDER              VARCHAR(8),
  BIRTHPLACE          VARCHAR(255),
  ADDRESS             VARCHAR(255),
  CITY                VARCHAR(100),
  STATE               VARCHAR(100),
  COUNTY              VARCHAR(100),
  FIPS                VARCHAR(16),
  ZIP                 VARCHAR(16),
  LAT                 VARCHAR(32),
  LON                 VARCHAR(32),
  HEALTHCARE_EXPENSES VARCHAR(32),
  HEALTHCARE_COVERAGE VARCHAR(32),
  INCOME              VARCHAR(32)
);

DROP TABLE IF EXISTS raw_organizations;
CREATE TABLE raw_organizations (
  Id          VARCHAR(64),
  NAME        VARCHAR(255),
  ADDRESS     VARCHAR(255),
  CITY        VARCHAR(100),
  STATE       VARCHAR(16),
  ZIP         VARCHAR(16),
  LAT         VARCHAR(32),
  LON         VARCHAR(32),
  PHONE       VARCHAR(64),
  REVENUE     VARCHAR(32),
  UTILIZATION VARCHAR(32)
);

DROP TABLE IF EXISTS raw_providers;
CREATE TABLE raw_providers (
  Id           VARCHAR(64),
  ORGANIZATION VARCHAR(64),
  NAME         VARCHAR(255),
  GENDER       VARCHAR(8),
  SPECIALITY   VARCHAR(100),
  ADDRESS      VARCHAR(255),
  CITY         VARCHAR(100),
  STATE        VARCHAR(16),
  ZIP          VARCHAR(16),
  LAT          VARCHAR(32),
  LON          VARCHAR(32),
  ENCOUNTERS   VARCHAR(32),
  PROCEDURES   VARCHAR(32)
);

DROP TABLE IF EXISTS raw_encounters;
CREATE TABLE raw_encounters (
  Id                  VARCHAR(64),
  START               VARCHAR(32),
  STOP                VARCHAR(32),
  PATIENT             VARCHAR(64),
  ORGANIZATION        VARCHAR(64),
  PROVIDER            VARCHAR(64),
  PAYER               VARCHAR(64),
  ENCOUNTERCLASS      VARCHAR(32),
  CODE                VARCHAR(32),
  DESCRIPTION         VARCHAR(255),
  BASE_ENCOUNTER_COST VARCHAR(32),
  TOTAL_CLAIM_COST    VARCHAR(32),
  PAYER_COVERAGE      VARCHAR(32),
  REASONCODE          VARCHAR(32),
  REASONDESCRIPTION   VARCHAR(255)
);

DROP TABLE IF EXISTS raw_conditions;
CREATE TABLE raw_conditions (
  START       VARCHAR(32),
  STOP        VARCHAR(32),
  PATIENT     VARCHAR(64),
  ENCOUNTER   VARCHAR(64),
  SYSTEM      VARCHAR(32),
  CODE        VARCHAR(32),
  DESCRIPTION VARCHAR(255)
);

DROP TABLE IF EXISTS raw_observations;
CREATE TABLE raw_observations (
  DATE        VARCHAR(32),
  PATIENT     VARCHAR(64),
  ENCOUNTER   VARCHAR(64),
  CATEGORY    VARCHAR(64),
  CODE        VARCHAR(32),
  DESCRIPTION VARCHAR(255),
  VALUE       VARCHAR(255),
  UNITS       VARCHAR(64),
  TYPE        VARCHAR(16)
);

DROP TABLE IF EXISTS raw_procedures;
CREATE TABLE raw_procedures (
  START             VARCHAR(32),
  STOP              VARCHAR(32),
  PATIENT           VARCHAR(64),
  ENCOUNTER         VARCHAR(64),
  SYSTEM            VARCHAR(32),
  CODE              VARCHAR(32),
  DESCRIPTION       VARCHAR(255),
  BASE_COST         VARCHAR(32),
  REASONCODE        VARCHAR(32),
  REASONDESCRIPTION VARCHAR(255)
);
