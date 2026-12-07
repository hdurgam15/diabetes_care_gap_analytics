"""
cost_estimate.py
----------------
Translates the A1C testing care gap into dollar terms using public
benchmarks, to frame the finding for stakeholders (proposal: "translate
one care gap into an estimated cost or risk exposure").

Two numbers are reported:
  1. COST TO CLOSE THE GAP: what it would cost to test every patient who
     had no A1C test in the measurement period, at the Medicare Clinical
     Laboratory Fee Schedule (CLFS) rate for CPT 83036.
  2. RISK EXPOSURE: the annual diabetes-attributable medical spending
     carried by the patients in measure M2: no A1C test, no valid A1C
     result, or A1C > 9%, using the ADA national estimate.
     This is the spending that monitoring and control are meant to
     manage; it is NOT a claim that testing alone would save all of it.

Run:
    python analysis/cost_estimate.py
"""

from pathlib import Path

import pandas as pd

# ---------------------------------------------------------------------
# Public benchmarks (cite these in the report)
# ---------------------------------------------------------------------
# Medicare CLFS national payment rate, CPT 83036 (Hemoglobin A1c), CY2026.
# Verify against the CMS CLFS file:
#   https://www.cms.gov/medicare/payment/fee-schedules/clinical-laboratory-fee-schedule-clfs
A1C_TEST_COST = 9.49

# ADA: annual medical expenditure attributable to diabetes, per person (2022).
# Parker ED et al. Economic Costs of Diabetes in the U.S. in 2022.
# Diabetes Care. 2024;47(1):26-43. https://doi.org/10.2337/dci23-0085
ATTRIBUTABLE_COST_PER_PERSON = 12_022

DATA = Path(__file__).resolve().parent / "data" / "v_patient_gap_list.csv"
OUT = Path(__file__).resolve().parent / "results"


def main() -> None:
    OUT.mkdir(exist_ok=True)
    df = pd.read_csv(DATA)

    n_cohort = len(df)
    n_untested = int(df["gap_a1c_test"].sum())
    n_tested_poor = int(((df["a1c_tested"] == 1) & (df["last_a1c_value"] > 9)).sum())
    # tested, but every result failed validation (no usable value)
    n_tested_no_valid = int(((df["a1c_tested"] == 1) & (df["last_a1c_value"].isna())).sum())
    n_at_risk = int(df["a1c_poor_control"].sum())   # = the three groups above (measure M2)
    assert n_at_risk == n_untested + n_tested_poor + n_tested_no_valid

    cost_to_close = n_untested * A1C_TEST_COST
    # ADA recommends at least TWO A1C tests a year
    cost_to_close_two_tests = n_untested * A1C_TEST_COST * 2
    exposure = n_at_risk * ATTRIBUTABLE_COST_PER_PERSON

    rows = [
        ("Diabetic cohort (patients)", f"{n_cohort:,}"),
        ("Patients with NO A1C test in period", f"{n_untested:,} ({n_untested / n_cohort:.1%})"),
        ("Tested, but no valid A1C value", f"{n_tested_no_valid:,}"),
        ("Tested patients with A1C > 9%", f"{n_tested_poor:,}"),
        ("At-risk group = measure M2 (sum of the three rows above)",
         f"{n_at_risk:,} ({n_at_risk / n_cohort:.1%})"),
        ("", ""),
        ("Benchmark: Medicare CLFS rate, CPT 83036", f"${A1C_TEST_COST:,.2f} per test"),
        ("Cost to close gap (1 test each)", f"${cost_to_close:,.2f}"),
        ("Cost to close gap (2 tests each, ADA minimum)", f"${cost_to_close_two_tests:,.2f}"),
        ("", ""),
        ("Benchmark: ADA diabetes-attributable cost", f"${ATTRIBUTABLE_COST_PER_PERSON:,} per person per year"),
        ("Annual diabetes-attributable spending, at-risk group", f"${exposure:,.0f}"),
    ]
    table = pd.DataFrame(rows, columns=["Item", "Value"])
    print(table.to_string(index=False))

    if n_untested:
        ratio = ATTRIBUTABLE_COST_PER_PERSON / (A1C_TEST_COST * 2)
        print(f"\nInterpretation: testing one unmonitored patient twice a year costs "
              f"${A1C_TEST_COST * 2:,.2f}, about 1/{ratio:,.0f} of the "
              f"${ATTRIBUTABLE_COST_PER_PERSON:,} in diabetes-attributable spending that "
              f"patient carries each year.")

    table.to_csv(OUT / "cost_estimate.csv", index=False)
    print(f"\nSaved -> {(OUT / 'cost_estimate.csv').relative_to(OUT.parent.parent)}")


if __name__ == "__main__":
    main()
