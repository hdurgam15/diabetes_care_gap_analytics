# Diabetes Care Gap & Quality Measure Analytics with CDSS Support

**INFO-B 691 Capstone · Indiana University Indianapolis · Fall 2026 · Haritha Durgam**

A population-health analytics pipeline that finds which diabetic patients are overdue for ADA/CMS-recommended screenings, tests whether those care gaps vary significantly by clinic or visit pattern, estimates their cost, and surfaces them at the point of care through a rule-based clinical decision support (CDSS) web application.

> All data is **synthetic** (generated with [Synthea](https://github.com/synthetichealth/synthea)). It contains no real patient information, so no IRB approval is required.

## Research question

Which diabetic patients are overdue for ADA/CMS-recommended screenings? Does that care gap vary by provider, clinic or visit pattern, and is the variation statistically significant?

## Quality measures (measurement period: calendar year 2025)

| ID | Measure | Basis | Direction |
|---|---|---|---|
| M1 | A1C testing | ADA Standards of Care, Sec. 6 | Higher is better |
| M2 | A1C poor control (>9% or no valid result) | HEDIS glycemic status | Lower is better |
| M3 | Retinal eye exam | HEDIS EED; ADA Sec. 12 | Higher is better |
| M4 | Kidney health evaluation (eGFR **and** uACR) | HEDIS KED; ADA Sec. 11 | Higher is better |

**Cohort:** diabetes diagnosis, age 18–75, alive at the end of 2025, and at least one visit in 2025. Each patient is attributed to the provider they saw most often.

## Pipeline

```
Synthea CSV ──► etl/prepare_source_files.py ──► raw_* tables ──► data quality checks (dq_log)
                                                                       │
             reporting views ◄── care-gap measures ◄── cohort ◄── clean schema (dims + facts)
                   │
     ┌─────────────┼─────────────────────────┐
 Power BI    chi-square + cost         CDSS web app
 dashboard   (analysis/*.py)           (cdss_app/app.py)
```

## Repository structure

| Folder | Contents |
|---|---|
| `etl/` | `prepare_source_files.py`: extracts the needed files and columns from Synthea's output |
| `sql/` | `00`–`10`: numbered SQL scripts, run in order (schema, load, data quality, transform, cohort, measures, views, validation) |
| `analysis/` | `export_data.py`, `chi_square_analysis.py`, `cost_estimate.py`, plus the `data/` and `results/` they produce |
| `cdss_app/` | Streamlit CDSS application (`app.py`) and its rule engine (`cdss_rules.py`) |
| `dashboard/` | Power BI file and build guide |
| `docs/` | ERD, data dictionary (source-to-target mapping), data quality log, run guide |

## Tools

Synthea · MariaDB 10.11 (MySQL-compatible) · MySQL Workbench · Python (pandas, SciPy, matplotlib) · Power BI · Streamlit

MariaDB was used in place of the SQLite named in the pre-assessment. It was already installed (through XAMPP), it supports the window functions and CTEs the measure logic needs, and Power BI connects to it.

## How to reproduce

See **[docs/RUN_GUIDE.md](docs/RUN_GUIDE.md)** for step-by-step instructions. In short:

```bash
java -jar synthea-with-dependencies.jar -p 10000 -s 2026 --exporter.csv.export true --exporter.fhir.export false Indiana
python etl/prepare_source_files.py
# run sql/00 ... sql/10 in MySQL Workbench, in order
python analysis/export_data.py
python analysis/chi_square_analysis.py
python analysis/cost_estimate.py
streamlit run cdss_app/app.py
```

## Results

*(Fill in after running. Numbers come from `analysis/data/v_measure_summary.csv` and `analysis/results/`.)*

- Cohort: ___ patients across ___ clinics
- M1 A1C testing: ___% · M2 poor control: ___% · M3 eye exam: ___% · M4 kidney evaluation: ___%
- Clinic variation (chi-square, Monte Carlo p-value): ___
- Visit pattern variation: ___
- Cost to close the A1C testing gap: $___ · Diabetes-attributable spending in the at-risk group: $___

## Limitations

- Synthetic data reflects Synthea's clinical models, not real care patterns. The findings demonstrate the method, not real-world performance.
- Measures are simplified adaptations of HEDIS specifications. For example, the eye exam is counted in the measurement year only, and there are no exclusions for hospice or frailty.
- In Synthea each clinic has a single provider, so provider-level and clinic-level variation are the same test.

## References

- American Diabetes Association. *Standards of Care in Diabetes*, Sections 6, 11 and 12. Diabetes Care.
- NCQA. HEDIS diabetes measures: Glycemic Status Assessment, Eye Exam (EED), Kidney Health Evaluation (KED).
- Parker ED, et al. Economic Costs of Diabetes in the U.S. in 2022. *Diabetes Care*. 2024;47(1):26–43. doi:10.2337/dci23-0085
- CMS Clinical Laboratory Fee Schedule (CPT 83036).
- Walonoski J, et al. Synthea: An approach, method, and software mechanism for generating synthetic patients and the synthetic electronic health care record. *JAMIA*. 2018;25(3):230–238.
