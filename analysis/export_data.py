"""
export_data.py
--------------
Exports the reporting views from the database to CSV files, so that:
  * the statistical analysis (chi_square_analysis.py, cost_estimate.py),
  * the Power BI dashboard, and
  * the CDSS web application
all read the exact same, frozen copy of the results.

Run (in the project folder):
    python analysis/export_data.py
"""

from pathlib import Path

import pandas as pd
import pymysql

# ---------------------------------------------------------------------
# Database connection settings
#   XAMPP's MariaDB uses user "root" with an EMPTY password by default.
#   If you set a password, type it between the quotes below.
# ---------------------------------------------------------------------
DB_SETTINGS = {
    "host": "localhost",
    "port": 3306,
    "user": "root",
    "password": "",
    "database": "capstone_diabetes_db",
}

PROJECT_DIR = Path(__file__).resolve().parent.parent
ANALYSIS_DATA = PROJECT_DIR / "analysis" / "data"
CDSS_DATA = PROJECT_DIR / "cdss_app" / "data"

EXPORTS = {
    # view name                 : folders it is written to
    "v_patient_gap_list":        [ANALYSIS_DATA],
    "v_measure_summary":         [ANALYSIS_DATA],
    "v_compliance_by_clinic":    [ANALYSIS_DATA],
    "v_compliance_by_provider":  [ANALYSIS_DATA],
    "dq_log":                    [ANALYSIS_DATA],
    "v_cdss_patient_summary":    [CDSS_DATA],
}


def main() -> None:
    ANALYSIS_DATA.mkdir(parents=True, exist_ok=True)
    CDSS_DATA.mkdir(parents=True, exist_ok=True)

    conn = pymysql.connect(**DB_SETTINGS)
    try:
        for view, folders in EXPORTS.items():
            with conn.cursor() as cur:
                cur.execute(f"SELECT * FROM {view}")
                columns = [c[0] for c in cur.description]
                df = pd.DataFrame(cur.fetchall(), columns=columns)
            for folder in folders:
                out = folder / f"{view}.csv"
                df.to_csv(out, index=False)
                print(f"Saved {len(df):>6} rows -> {out.relative_to(PROJECT_DIR)}")
    finally:
        conn.close()

    print("\nDone. Next: python analysis/chi_square_analysis.py")


if __name__ == "__main__":
    main()
