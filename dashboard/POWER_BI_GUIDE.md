# Power BI Dashboard: Build Guide

The dashboard reads the CSV files that `analysis/export_data.py` creates, so it doesn't need a database driver. Save your finished file as `dashboard/diabetes_care_gap_dashboard.pbix`.

## 1. Load the data

1. Open **Power BI Desktop** → **Get data** → **Text/CSV**.
2. Load these files from `analysis/data/`, one at a time, clicking **Load** each time:
   - `v_patient_gap_list.csv` (main table)
   - `v_measure_summary.csv`
   - `v_compliance_by_clinic.csv`
3. In **Table view**, check that the flag columns (`a1c_tested`, `eye_exam_done`, and so on) have the data type **Whole number**.

## 2. Create the measures

In **Report view**, select the `v_patient_gap_list` table → **New measure**. Paste each line below as its own measure:

```DAX
Cohort Patients = COUNTROWS(v_patient_gap_list)
A1C Testing % = AVERAGE(v_patient_gap_list[a1c_tested])
A1C Poor Control % = AVERAGE(v_patient_gap_list[a1c_poor_control])
Eye Exam % = AVERAGE(v_patient_gap_list[eye_exam_done])
Kidney Eval % = AVERAGE(v_patient_gap_list[kidney_eval_done])
Patients With Any Gap = SUM(v_patient_gap_list[any_screening_gap])
Any Gap % = AVERAGE(v_patient_gap_list[any_screening_gap])
```

Select each % measure and set **Format → Percentage** with 1 decimal place.

## 3. Build four pages

### Page 1: Overview
- **5 cards:** Cohort Patients, A1C Testing %, Eye Exam %, Kidney Eval %, A1C Poor Control %
- **Clustered bar chart:** from `v_measure_summary`, Y-axis = `measure_name`, X-axis = `rate_pct`
- **Donut chart:** Legend = `open_screening_gaps`, Values = Cohort Patients (shows how many patients have 0, 1, 2 or 3 gaps)
- **Text box:** "Measurement period: Jan 1 – Dec 31, 2025 · Synthetic Synthea data"

### Page 2: Clinic variation
- **Slicer:** `patients` from `v_compliance_by_clinic`, set to "Greater than or equal to" 5
- **Table:** `clinic_name`, `clinic_city`, `patients`, `pct_a1c_tested`, `pct_eye_exam`, `pct_kidney_eval`, `pct_a1c_poor_control`
  - Conditional formatting → **Background color** on the % columns (red = low, green = high; reverse it for poor control)
- **Image:** insert `analysis/results/funnel_plots.png` (Insert → Image)
- **Text box:** a one-line summary of the chi-square result

### Page 3: Visit pattern and age
- **Clustered column chart:** X-axis = `visit_pattern`, Y-axis = A1C Testing %, Eye Exam %, Kidney Eval %
- **Clustered column chart:** X-axis = `age_group`, same three measures
- Sort `visit_pattern` in logical order: in **Table view**, add a sort column, or rename the values "1) 1-2 visits", "2) 3-5 visits", and so on

### Page 4: Patient worklist (actionable gap list)
- **Slicers:** `clinic_name`, `age_group`, and a slicer on `any_screening_gap` set to 1
- **Table:** `patient_name`, `clinic_name`, `provider_name`, `last_a1c_date`, `last_a1c_value`, `gap_a1c_test`, `gap_eye_exam`, `gap_kidney_eval`
  - Conditional formatting → **Icons** on the gap columns (1 = red ✗, 0 = green ✓)

## 4. Finish
- Apply one theme (View → Themes) and use the same colors on every page.
- **File → Save as** `dashboard/diabetes_care_gap_dashboard.pbix`.
- Take a screenshot of each page, save them in `dashboard/screenshots/`, and use them in your report and README.
