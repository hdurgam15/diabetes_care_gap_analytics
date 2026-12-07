# Data Dictionary and Source-to-Target Mapping

**Source:** Synthea CSV export (seed 2026, Indiana population), filtered by `etl/prepare_source_files.py`.
**Target:** MariaDB database `capstone_diabetes_db`.
**Layers:** `raw_*` (untouched copy of the source, all text) → clean dimension/fact tables → cohort and measure tables → reporting views.

Timestamps are stored in UTC, as Synthea provides them. Blank strings in the source become `NULL` in the clean layer.

---

## dim_patient: one row per patient

| Target column | Type | Source (file.column) | Transformation |
|---|---|---|---|
| patient_id | VARCHAR(64), PK | patients.Id | Deduplicated: one row per Id |
| first_name | VARCHAR(100) | patients.FIRST | Digits removed (Synthea adds numbers, e.g. `Maria123`) |
| last_name | VARCHAR(100) | patients.LAST | Digits removed |
| birth_date | DATE | patients.BIRTHDATE | `STR_TO_DATE('%Y-%m-%d')` |
| death_date | DATE, nullable | patients.DEATHDATE | Blank → NULL (patient alive) |
| gender | CHAR(1) | patients.GENDER | Blank → NULL |
| race | VARCHAR(50) | patients.RACE | Blank → NULL |
| ethnicity | VARCHAR(50) | patients.ETHNICITY | Blank → NULL |
| city / county / zip | VARCHAR | patients.CITY / COUNTY / ZIP | Blank → NULL |
| *(not loaded)* | | SSN, DRIVERS, PASSPORT, ADDRESS, LAT, LON | **Excluded on purpose:** direct identifiers aren't needed for the analysis (data minimization) |

## dim_organization: one row per clinic or facility

| Target column | Type | Source | Transformation |
|---|---|---|---|
| organization_id | VARCHAR(64), PK | organizations.Id | Deduplicated |
| org_name | VARCHAR(255) | organizations.NAME | none |
| city / zip | VARCHAR | organizations.CITY / ZIP | Blank → NULL |

## dim_provider: one row per provider

| Target column | Type | Source | Transformation |
|---|---|---|---|
| provider_id | VARCHAR(64), PK | providers.Id | Deduplicated |
| organization_id | VARCHAR(64), FK | providers.ORGANIZATION | Unknown organization → NULL |
| provider_name | VARCHAR(255) | providers.NAME | Digits removed |
| gender | CHAR(1) | providers.GENDER | Blank → NULL |
| specialty | VARCHAR(100) | providers.SPECIALITY | Blank → NULL |

## fact_encounter: one row per visit

| Target column | Type | Source | Transformation |
|---|---|---|---|
| encounter_id | VARCHAR(64), PK | encounters.Id | Deduplicated |
| patient_id | VARCHAR(64), FK | encounters.PATIENT | Orphans (unknown patient) excluded |
| organization_id | VARCHAR(64), FK | encounters.ORGANIZATION | Unknown → NULL |
| provider_id | VARCHAR(64), FK | encounters.PROVIDER | Unknown → NULL |
| encounter_class | VARCHAR(32) | encounters.ENCOUNTERCLASS | e.g. wellness, ambulatory, outpatient, emergency, inpatient |
| encounter_code / encounter_desc | VARCHAR | encounters.CODE / DESCRIPTION | SNOMED-CT |
| start_ts | DATETIME | encounters.START | ISO 8601 `2019-02-17T05:07:38Z` → DATETIME; unparseable rows excluded |
| stop_ts | DATETIME, nullable | encounters.STOP | Blank, or earlier than START → NULL |
| total_claim_cost | DECIMAL(12,2) | encounters.TOTAL_CLAIM_COST | Text → number |

## fact_condition: one row per diagnosis

| Target column | Type | Source | Transformation |
|---|---|---|---|
| condition_id | INT, PK | (generated) | Auto-increment surrogate key |
| patient_id | VARCHAR(64), FK | conditions.PATIENT | Orphans excluded |
| encounter_id | VARCHAR(64) | conditions.ENCOUNTER | none |
| code_system | VARCHAR(32) | conditions.SYSTEM | none (SNOMED-CT) |
| condition_code / condition_desc | VARCHAR | conditions.CODE / DESCRIPTION | none |
| onset_date | DATE | conditions.START | `STR_TO_DATE('%Y-%m-%d')` |
| resolved_date | DATE, nullable | conditions.STOP | Blank → NULL (condition still active) |

Deduplicated on patient + encounter + code + onset date.

## fact_observation: measure lab results only

| Target column | Type | Source | Transformation |
|---|---|---|---|
| observation_id | INT, PK | (generated) | Auto-increment |
| patient_id | VARCHAR(64), FK | observations.PATIENT | Orphans excluded |
| obs_ts | DATETIME | observations.DATE | ISO 8601 → DATETIME |
| loinc_code | VARCHAR(32) | observations.CODE | **Scoped** to 4548-4 (A1C), 33914-3 (eGFR), 14959-1 (uACR) |
| obs_desc | VARCHAR(255) | observations.DESCRIPTION | none |
| value_num | DECIMAL(10,2), nullable | observations.VALUE | Text → number; non-numeric rows excluded; A1C outside 3–20% → NULL |
| is_value_valid | TINYINT | (derived) | 1 = usable value; 0 = failed the plausibility check |
| units | VARCHAR(64) | observations.UNITS | eGFR standardized to `mL/min/1.73m2` |

Deduplicated on patient + code + timestamp. For duplicate eGFR results, the **lower** value is kept (clinically conservative).

## fact_procedure: retinal eye exams only

| Target column | Type | Source | Transformation |
|---|---|---|---|
| procedure_id | INT, PK | (generated) | Auto-increment |
| patient_id | VARCHAR(64), FK | procedures.PATIENT | Orphans excluded |
| procedure_ts | DATETIME | procedures.START | ISO 8601 → DATETIME |
| procedure_code / procedure_desc | VARCHAR | procedures.CODE / DESCRIPTION | **Scoped** to 722161008 (diabetic retinal eye exam) and 700070005 (retinal OCT) |
| base_cost | DECIMAL(12,2) | procedures.BASE_COST | Text → number |

## ref_value_set: code lists that define the measures

| value_set | Meaning | Code system | Used by |
|---|---|---|---|
| DIABETES | Diabetes diagnoses (prediabetes excluded) | SNOMED-CT | Cohort denominator |
| HBA1C | Hemoglobin A1c | LOINC | M1, M2 |
| EGFR | Estimated glomerular filtration rate | LOINC | M4 |
| UACR | Urine albumin-creatinine ratio | LOINC | M4 |
| EYE_EXAM | Retinal eye exam / retinal imaging | SNOMED-CT | M3 |

## Analytical tables

**ref_measurement_period** holds one row: `period_start` 2025-01-01, `period_end` 2025-12-31.

**cohort_diabetes**: one row per eligible patient.

| Column | Meaning |
|---|---|
| patient_id | PK |
| age_at_period_end, age_group | Age on 2025-12-31; groups 18-44, 45-64, 65-75 |
| diabetes_onset_date | Earliest diabetes diagnosis |
| encounters_in_period | Number of visits in 2025 |
| attributed_provider_id / attributed_org_id | Provider seen most often (primary-care visits first; ties go to the latest visit) and that provider's clinic |

**patient_care_gaps**: one row per cohort patient. 1 = yes, 0 = no.

| Column | Definition |
|---|---|
| a1c_tested | ≥1 A1C result in the period (any value) |
| last_a1c_value | Most recent **valid** A1C in the period |
| a1c_poor_control | Last valid A1C > 9%, OR no valid A1C in the period |
| eye_exam_done | ≥1 retinal eye exam procedure in the period |
| kidney_eval_done | Both an eGFR AND a uACR in the period |
| gap_a1c_test / gap_eye_exam / gap_kidney_eval | 1 − the matching "done" flag |
| open_screening_gaps | Sum of the three gap flags (0–3) |
| any_screening_gap | 1 if open_screening_gaps > 0 |

## Reporting views

| View | Grain | Consumer |
|---|---|---|
| v_patient_gap_list | Patient (adds name, provider, clinic, visit pattern) | Power BI, chi-square, cost estimate |
| v_measure_summary | Measure | Power BI KPI cards |
| v_compliance_by_clinic | Clinic | Power BI, chi-square |
| v_compliance_by_provider | Provider | Power BI |
| v_cdss_patient_summary | Living diabetic patient (latest dates and values, any year) | CDSS web app |
