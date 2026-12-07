"""
chi_square_analysis.py
----------------------
Research question: does the diabetes care gap vary by clinic (provider)
or by visit pattern, and is that variation statistically significant or
within expected random noise?

For each screening measure (A1C test, eye exam, kidney evaluation) and
for A1C poor control, this script runs a chi-square test of independence:

  H0 (null):        the measure rate is the same in every group
                    (any differences are random noise)
  H1 (alternative): the measure rate differs between groups

Test 1. CLINIC VARIATION (the proposal's main question)
        Clinics with at least MIN_CLINIC_PATIENTS cohort patients.
        In Synthea each clinic has exactly one provider, so clinic-level
        and provider-level variation are the same test.
        Because many clinics are small, several cells have an expected
        count below 5, which makes the usual chi-square p-value
        unreliable. The PRIMARY p-value is therefore a Monte Carlo
        (permutation) p-value: the clinic labels are shuffled
        N_PERMUTATIONS times to build the distribution of the chi-square
        statistic under H0. This is the standard fix for sparse tables.
Test 2. VISIT PATTERN (number of visits in the measurement period)
Test 3. AGE GROUP (secondary)

Effect size: Cramer's V (0.1 small, 0.3 medium, 0.5 large).
Multiple testing: 4 measures are tested per factor, so a Bonferroni-
adjusted significance level of 0.05 / 4 = 0.0125 is also reported.

Outputs (analysis/results/):
  chi_square_results.csv   one row per test
  funnel_plots.png         clinic rates vs clinic size with 95% limits

Run:
    python analysis/chi_square_analysis.py
"""

from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.ticker
import numpy as np
import pandas as pd
from scipy.stats import chi2_contingency

MIN_CLINIC_PATIENTS = 5
N_PERMUTATIONS = 10_000
ALPHA = 0.05
ALPHA_BONFERRONI = ALPHA / 4
RANDOM_SEED = 2026

MEASURES = {
    "a1c_tested": "M1 A1C testing",
    "a1c_poor_control": "M2 A1C poor control (>9%)",
    "eye_exam_done": "M3 Retinal eye exam",
    "kidney_eval_done": "M4 Kidney health evaluation",
}

HERE = Path(__file__).resolve().parent
DATA = HERE / "data" / "v_patient_gap_list.csv"
OUT = HERE / "results"


def chi_square(df: pd.DataFrame, group_col: str, measure: str, permute: bool) -> dict:
    """Chi-square test of independence for one measure across groups."""
    table = pd.crosstab(df[group_col], df[measure])
    if table.shape[1] < 2:              # everyone met (or missed) the measure
        return {}
    chi2, p_asym, dof, expected = chi2_contingency(table, correction=False)
    n = table.to_numpy().sum()
    cramers_v = np.sqrt(chi2 / (n * (min(table.shape) - 1)))
    pct_small = float((expected < 5).mean() * 100)

    p_perm = np.nan
    if permute:
        rng = np.random.default_rng(RANDOM_SEED)
        groups = pd.factorize(df[group_col], sort=True)[0]   # same order as crosstab
        outcome = df[measure].to_numpy().astype(int)
        k = groups.max() + 1
        # expected counts do not change when labels are shuffled
        exp = expected.ravel()
        exceed = 0
        for _ in range(N_PERMUTATIONS):
            shuffled = rng.permutation(groups)
            observed = np.bincount(shuffled * 2 + outcome, minlength=k * 2)
            stat = ((observed - exp) ** 2 / exp).sum()
            exceed += stat >= chi2 - 1e-9
        p_perm = (exceed + 1) / (N_PERMUTATIONS + 1)

    p_used = p_perm if permute else p_asym
    rates = df.groupby(group_col)[measure].mean() * 100
    return {
        "groups": table.shape[0],
        "patients": int(n),
        "chi_square": round(chi2, 2),
        "df": int(dof),
        "p_value_asymptotic": round(p_asym, 4),
        "p_value_monte_carlo": round(p_perm, 4) if permute else "",
        "p_value_used": round(p_used, 4),
        "pct_cells_expected_lt5": round(pct_small, 1),
        "cramers_v": round(cramers_v, 3),
        "lowest_group_rate_pct": round(rates.min(), 1),
        "highest_group_rate_pct": round(rates.max(), 1),
        "significant_0.05": "Yes" if p_used < ALPHA else "No",
        "significant_bonferroni_0.0125": "Yes" if p_used < ALPHA_BONFERRONI else "No",
    }


def funnel_plots(df: pd.DataFrame) -> None:
    """Funnel plot: each dot is a clinic; outside the funnel = unusual variation."""
    clinics = df.groupby("organization_id").agg(
        patients=("patient_id", "count"),
        **{m: (m, "mean") for m in ["a1c_tested", "eye_exam_done", "kidney_eval_done"]})
    fig, axes = plt.subplots(1, 3, figsize=(15, 4.5), sharey=True)
    for ax, m in zip(axes, ["a1c_tested", "eye_exam_done", "kidney_eval_done"]):
        p = df[m].mean()
        n = np.arange(1, clinics["patients"].max() + 1)
        se = np.sqrt(p * (1 - p) / n)
        ax.fill_between(n, np.clip(p - 1.96 * se, 0, 1) * 100, np.clip(p + 1.96 * se, 0, 1) * 100,
                        color="#d9d9d9", label="95% control limits")
        ax.axhline(p * 100, color="#555555", lw=1, ls="--", label=f"Overall {p:.0%}")
        ax.scatter(clinics["patients"], clinics[m] * 100, s=18, alpha=0.6, color="#1f5aa6",
                   label="Clinic")
        ax.set_title(MEASURES[m])
        ax.set_xlabel("Cohort patients at clinic")
        ax.set_ylim(-5, 105)
        ax.xaxis.set_major_locator(matplotlib.ticker.MaxNLocator(integer=True))
    axes[0].set_ylabel("Clinic rate (%)")
    axes[0].legend(loc="lower right", fontsize=8)
    fig.suptitle("Clinic-level variation in diabetes care measures (funnel plots)")
    fig.tight_layout()
    fig.savefig(OUT / "funnel_plots.png", dpi=150)
    plt.close(fig)


def main() -> None:
    OUT.mkdir(exist_ok=True)
    df = pd.read_csv(DATA)

    clinic_counts = df["organization_id"].value_counts()
    big = clinic_counts[clinic_counts >= MIN_CLINIC_PATIENTS].index
    df_clinic = df[df["organization_id"].isin(big)]
    print(f"Cohort: {len(df)} patients across {df['organization_id'].nunique()} clinics")
    print(f"Clinic test uses {len(big)} clinics with >= {MIN_CLINIC_PATIENTS} patients "
          f"({len(df_clinic)} patients)\n")

    tests = [
        ("Clinic (provider)", df_clinic, "organization_id", True),
        ("Visit pattern", df, "visit_pattern", False),
        ("Age group", df, "age_group", False),
    ]
    rows = []
    for factor, data, col, permute in tests:
        for m, label in MEASURES.items():
            print(f"Running: {factor:<18} x {label} ...", flush=True)
            r = chi_square(data, col, m, permute)
            if r:
                rows.append({"factor": factor, "measure": label, **r})

    results = pd.DataFrame(rows)
    results.to_csv(OUT / "chi_square_results.csv", index=False)
    funnel_plots(df)

    pd.set_option("display.width", 200)
    show = ["factor", "measure", "groups", "chi_square", "df", "p_value_used",
            "cramers_v", "lowest_group_rate_pct", "highest_group_rate_pct",
            "significant_0.05", "significant_bonferroni_0.0125"]
    print("\n" + results[show].to_string(index=False))
    print(f"\nSaved -> analysis/results/chi_square_results.csv and funnel_plots.png")


if __name__ == "__main__":
    main()
