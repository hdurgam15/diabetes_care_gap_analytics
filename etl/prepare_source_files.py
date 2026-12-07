"""
prepare_source_files.py  (ETL step 1: Extract)
----------------------------------------------
Synthea's full CSV export is very large (observations.csv alone is
over 1 GB). This script creates a smaller, analysis-ready extract:

  * Keeps the 7 files the project needs (patients, organizations,
    providers, encounters, conditions, procedures, observations).
  * observations.csv -> only the measure lab codes (A1C, eGFR, uACR)
  * procedures.csv   -> only the retinal eye exam codes
  * Writes a FIXED set of columns in a FIXED order, so the SQL load
    script works no matter which Synthea version produced the files.
  * Uses plain '\n' line endings (no hidden Windows '\r').
  * Prints and saves a row-count log (rows read vs rows written) for the
    data quality documentation.

Run (in the project folder):
    python etl/prepare_source_files.py

Input  : C:/SYNTHEA_CAPSTONE/output/csv/
Output : C:/SYNTHEA_CAPSTONE/output/csv_capstone/
"""

import csv
import sys
from pathlib import Path

# ---------------------------------------------------------------------
# Folders (change these if your files are somewhere else)
# ---------------------------------------------------------------------
SOURCE_DIR = Path("C:/SYNTHEA_CAPSTONE/output/csv")
TARGET_DIR = Path("C:/SYNTHEA_CAPSTONE/output/csv_capstone")

# Allow running with custom folders:  python prepare_source_files.py <src> <dst>
if len(sys.argv) == 3:
    SOURCE_DIR, TARGET_DIR = Path(sys.argv[1]), Path(sys.argv[2])

# Measure codes kept from the two very large files
MEASURE_LAB_CODES = {"4548-4", "33914-3", "14959-1"}     # A1C, eGFR, uACR
EYE_EXAM_CODES = {"722161008", "700070005"}              # retinal exam, retinal OCT

# Columns written for each file (must match sql/01_create_raw_tables.sql)
FILES = {
    "patients": ["Id", "BIRTHDATE", "DEATHDATE", "SSN", "DRIVERS", "PASSPORT", "PREFIX",
                 "FIRST", "MIDDLE", "LAST", "SUFFIX", "MAIDEN", "MARITAL", "RACE",
                 "ETHNICITY", "GENDER", "BIRTHPLACE", "ADDRESS", "CITY", "STATE", "COUNTY",
                 "FIPS", "ZIP", "LAT", "LON", "HEALTHCARE_EXPENSES", "HEALTHCARE_COVERAGE",
                 "INCOME"],
    "organizations": ["Id", "NAME", "ADDRESS", "CITY", "STATE", "ZIP", "LAT", "LON",
                      "PHONE", "REVENUE", "UTILIZATION"],
    "providers": ["Id", "ORGANIZATION", "NAME", "GENDER", "SPECIALITY", "ADDRESS", "CITY",
                  "STATE", "ZIP", "LAT", "LON", "ENCOUNTERS", "PROCEDURES"],
    "encounters": ["Id", "START", "STOP", "PATIENT", "ORGANIZATION", "PROVIDER", "PAYER",
                   "ENCOUNTERCLASS", "CODE", "DESCRIPTION", "BASE_ENCOUNTER_COST",
                   "TOTAL_CLAIM_COST", "PAYER_COVERAGE", "REASONCODE", "REASONDESCRIPTION"],
    "conditions": ["START", "STOP", "PATIENT", "ENCOUNTER", "SYSTEM", "CODE", "DESCRIPTION"],
    "procedures": ["START", "STOP", "PATIENT", "ENCOUNTER", "SYSTEM", "CODE", "DESCRIPTION",
                   "BASE_COST", "REASONCODE", "REASONDESCRIPTION"],
    "observations": ["DATE", "PATIENT", "ENCOUNTER", "CATEGORY", "CODE", "DESCRIPTION",
                     "VALUE", "UNITS", "TYPE"],
}

ROW_FILTERS = {
    "observations": lambda row: row["CODE"] in MEASURE_LAB_CODES,
    "procedures": lambda row: row["CODE"] in EYE_EXAM_CODES,
}


def main() -> None:
    if not SOURCE_DIR.exists():
        sys.exit(f"ERROR: source folder not found: {SOURCE_DIR}")
    TARGET_DIR.mkdir(parents=True, exist_ok=True)

    log = []
    for name, columns in FILES.items():
        src = SOURCE_DIR / f"{name}.csv"
        dst = TARGET_DIR / f"{name}.csv"
        if not src.exists():
            sys.exit(f"ERROR: missing file {src}")

        keep = ROW_FILTERS.get(name, lambda row: True)
        read = written = 0
        print(f"Processing {name}.csv ...", end=" ", flush=True)
        with open(src, newline="", encoding="utf-8") as fin, \
             open(dst, "w", newline="", encoding="utf-8") as fout:
            reader = csv.DictReader(fin)
            missing = [c for c in columns if c not in reader.fieldnames]
            writer = csv.writer(fout, lineterminator="\n")
            writer.writerow(columns)
            for row in reader:
                read += 1
                if keep(row):
                    writer.writerow([row.get(c, "") for c in columns])
                    written += 1
        note = f" (columns not in this Synthea version, left blank: {missing})" if missing else ""
        print(f"{read:,} rows read, {written:,} written{note}")
        log.append((name, read, written))

    log_file = TARGET_DIR / "extract_log.csv"
    with open(log_file, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(["file", "rows_read", "rows_written"])
        w.writerows(log)
    print(f"\nDone. Extract log saved to {log_file}")


if __name__ == "__main__":
    main()
