# Run Guide: Step by Step (Windows)

Do the parts in order. Each part says what you should see when it worked.

---

## Part 0: One-time setup

**0.1 Put the project folder in place**
Unzip `diabetes-care-gap-analytics.zip` to `C:\diabetes-care-gap-analytics`.

**0.2 Install Python** (skip this if `python --version` already works in Command Prompt)
1. Go to python.org → Downloads → download Python 3.12 or newer.
2. On the first installer screen, **tick "Add python.exe to PATH"**, then click Install Now.
3. Open a **new** Command Prompt and type `python --version`. You should see `Python 3.x.x`.

**0.3 Install the Python packages**
```
cd C:\diabetes-care-gap-analytics
python -m pip install -r requirements.txt
```
✅ This ends with "Successfully installed ...".

**0.4 Increase the Workbench timeout**
Workbench: **Edit → Preferences → SQL Editor** → set **DBMS connection read time out** to `1200` → OK → close and reopen Workbench.

---

## Part 1: Extract the source files

```
cd C:\diabetes-care-gap-analytics
python etl\prepare_source_files.py
```
✅ You see one line per file, for example `observations.csv ... 8,000,000 rows read, 250,000 written`, then `Done`.
A new folder, `C:\SYNTHEA_CAPSTONE\output\csv_capstone`, now exists.

---

## Part 2: Build the database (MySQL Workbench)

For **each** SQL file below, in order:
1. **File → Open SQL Script** → choose the file from `C:\diabetes-care-gap-analytics\sql\`
2. Click the **lightning bolt ⚡** (runs the whole script)
3. Check the result at the bottom, as described below

| Script | What it does | ✅ What you should see |
|---|---|---|
| `00_create_database.sql` | Creates the database | Green ticks in Output |
| `01_create_raw_tables.sql` | Creates the raw tables | Green ticks |
| `02_load_raw_data.sql` | Loads the CSVs (a few minutes) | A row count for each of the 7 tables, none of them 0 |
| `03_profile_raw_data.sql` | Explores the data | Several result tabs. Look through them. |
| `04_create_clean_schema.sql` | Creates the clean tables | Green ticks |
| `05_data_quality_checks.sql` | Runs 21 quality checks | The `dq_log` table, 21 rows |
| `06_transform_load_clean.sql` | Loads the clean tables | A raw vs. clean row count table |
| `07_define_cohort.sql` | Builds the diabetic cohort | Cohort size (roughly 800–900) |
| `08_care_gap_measures.sql` | Calculates the measures | One row with the 4 measure rates |
| `09_reporting_views.sql` | Creates the reporting views | The measure summary and top clinics |
| `10_validate_measures.sql` | Validates the results | **0 mismatches**, and two equal cohort counts |

📸 Take a screenshot of each result. They are evidence for your report.

---

## Part 3: Export and analyze (Command Prompt)

```
cd C:\diabetes-care-gap-analytics
python analysis\export_data.py
python analysis\chi_square_analysis.py
python analysis\cost_estimate.py
```
✅ `export_data.py` prints "Saved ... rows" six times.
✅ `chi_square_analysis.py` prints a results table. `analysis\results\` now contains `chi_square_results.csv` and `funnel_plots.png`.
✅ `cost_estimate.py` prints the cost table.

---

## Part 4: Run the CDSS web app

```
cd C:\diabetes-care-gap-analytics
streamlit run cdss_app\app.py
```
✅ Your browser opens the app. Pick a patient in the left panel to see their care alerts.
Press **Ctrl + C** in Command Prompt to stop the app.

---

## Part 5: Power BI dashboard

Follow `dashboard\POWER_BI_GUIDE.md`.

---

## Part 6: Publish (GitHub + Streamlit Community Cloud)

1. On github.com (account **hdurgam15**), click **New repository** → name it `diabetes-care-gap-analytics` → **Public** → Create.
2. On the new repo page, click **uploading an existing file**, drag in **everything inside** `C:\diabetes-care-gap-analytics`, then click **Commit changes**.
3. Go to share.streamlit.io → sign in with GitHub → **Create app** → choose the repo → **Main file path:** `cdss_app/app.py` → **Deploy**.
4. Add the app link to the top of the README.

---

## Troubleshooting

| Problem | Fix |
|---|---|
| `02` fails with **"The MariaDB server is running with the --secure-file-priv option"** | Open `C:\xampp\mysql\bin\my.ini` in Notepad. Under `[mysqld]`, add the line `secure_file_priv=""`. Save, then in the XAMPP Control Panel click **Stop** and **Start** next to MySQL. |
| `02` fails with **"Access denied ... FILE"** | Change every `LOAD DATA INFILE` to `LOAD DATA LOCAL INFILE` (use Ctrl+H), then in Workbench: home 🏠 → right-click your connection → **Edit Connection → Advanced** → in "Others", add `OPT_LOCAL_INFILE=1`. |
| **"Lost connection to MySQL server during query"** | The timeout is too short. Repeat step 0.4. |
| `export_data.py`: **"Access denied for user 'root'"** | Your MariaDB has a password. Type it between the quotes in `DB_SETTINGS` near the top of `analysis/export_data.py`. |
| `python` is not recognized | Reinstall Python and tick **"Add python.exe to PATH"**. |
| `streamlit` is not recognized | Use `python -m streamlit run cdss_app\app.py` |
