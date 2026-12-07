"""
cdss_rules.py
-------------
The rule engine for the CDSS web application.

Each rule takes one patient's most recent care dates/values and returns
an alert when guideline-recommended care is due or a result needs review.
Rules are kept in this separate file so they are easy to read, test and
cite in the report.

Guideline basis: American Diabetes Association (ADA) Standards of Care in
Diabetes (Sections 6, 11 and 12) and HEDIS diabetes measure thresholds.
"""

from dataclasses import dataclass
from datetime import date
from typing import Optional

import pandas as pd

# Intervals (days) and thresholds used by the rules
A1C_INTERVAL_AT_GOAL = 182        # ~6 months: ADA, at least twice a year if meeting goals
A1C_INTERVAL_NOT_AT_GOAL = 91     # ~3 months: ADA, quarterly if not meeting goals
A1C_GOAL = 7.0                    # ADA general A1C goal for many adults
A1C_POOR_CONTROL = 9.0            # HEDIS poor-control threshold
EYE_EXAM_INTERVAL = 365           # ADA: retinal exam yearly (1-2 yrs if no retinopathy)
KIDNEY_INTERVAL = 365             # ADA: uACR and eGFR at least once a year
EGFR_REDUCED = 60                 # mL/min/1.73m2: below this = reduced kidney function
UACR_ELEVATED = 30                # mg/g: at or above this = albuminuria


@dataclass
class Alert:
    priority: str        # "High", "Medium" or "Info"
    title: str
    detail: str
    recommendation: str
    guideline: str


def _days_since(d: Optional[date], as_of: date) -> Optional[int]:
    if d is None or pd.isna(d):
        return None
    return (as_of - d).days


def evaluate_patient(p: dict, as_of: date) -> list[Alert]:
    """Apply every rule to one patient. `p` is one row of the summary table."""
    alerts: list[Alert] = []

    # --- Rule 1: A1C due --------------------------------------------------
    a1c_value = p.get("last_a1c_value")
    a1c_days = _days_since(p.get("last_a1c_date"), as_of)
    if a1c_days is None:
        alerts.append(Alert(
            "High", "A1C: no result on file",
            "No hemoglobin A1C result has been recorded for this patient.",
            "Order an A1C test.",
            "ADA Standards of Care, Sec. 6: assess A1C at least twice a year."))
    else:
        at_goal = a1c_value is not None and not pd.isna(a1c_value) and a1c_value < A1C_GOAL
        interval = A1C_INTERVAL_AT_GOAL if at_goal else A1C_INTERVAL_NOT_AT_GOAL
        if a1c_days > interval:
            months = round(a1c_days / 30.4)
            alerts.append(Alert(
                "Medium" if at_goal else "High",
                "A1C test overdue",
                f"Last A1C was {a1c_days} days ago (about {months} months). "
                f"Recommended every {'6' if at_goal else '3'} months for a patient "
                f"{'meeting' if at_goal else 'not meeting'} the <{A1C_GOAL}% goal.",
                "Order an A1C test.",
                "ADA Standards of Care, Sec. 6: at least twice a year if meeting "
                "goals; quarterly if not meeting goals."))

    # --- Rule 2: A1C above poor-control threshold -------------------------
    if a1c_value is not None and not pd.isna(a1c_value) and a1c_value > A1C_POOR_CONTROL:
        alerts.append(Alert(
            "High", f"A1C {a1c_value:.1f}% is above {A1C_POOR_CONTROL:.0f}%",
            "Most recent A1C is in the HEDIS poor-control range.",
            "Review the treatment plan and self-management support.",
            "HEDIS Glycemic Status Assessment: >9% = poor control."))

    # --- Rule 3: Retinal eye exam due -------------------------------------
    eye_days = _days_since(p.get("last_eye_exam_date"), as_of)
    if eye_days is None or eye_days > EYE_EXAM_INTERVAL:
        detail = ("No retinal eye exam on file." if eye_days is None
                  else f"Last retinal eye exam was {eye_days} days ago.")
        alerts.append(Alert(
            "Medium", "Retinal eye exam due", detail,
            "Refer for a dilated retinal exam or retinal imaging.",
            "ADA Standards of Care, Sec. 12: retinal exam yearly "
            "(every 1-2 years if no retinopathy)."))

    # --- Rule 4: Kidney health evaluation due (needs BOTH tests) ----------
    egfr_days = _days_since(p.get("last_egfr_date"), as_of)
    uacr_days = _days_since(p.get("last_uacr_date"), as_of)
    missing = []
    if egfr_days is None or egfr_days > KIDNEY_INTERVAL:
        missing.append("eGFR (blood)")
    if uacr_days is None or uacr_days > KIDNEY_INTERVAL:
        missing.append("urine albumin-creatinine ratio (uACR)")
    if missing:
        alerts.append(Alert(
            "Medium", "Kidney health evaluation due",
            "Not done in the last 12 months: " + " and ".join(missing) + ".",
            "Order " + " and ".join(missing) + ".",
            "ADA Standards of Care, Sec. 11: assess uACR and eGFR at least "
            "once a year (HEDIS KED requires both)."))

    # --- Rule 5: Abnormal kidney results (informational) ------------------
    egfr = p.get("last_egfr_value")
    if egfr is not None and not pd.isna(egfr) and egfr < EGFR_REDUCED:
        alerts.append(Alert(
            "Info", f"Reduced kidney function (eGFR {egfr:.0f})",
            f"Most recent eGFR is below {EGFR_REDUCED} mL/min/1.73m².",
            "Review kidney function and medication dosing.",
            "ADA Standards of Care, Sec. 11 (chronic kidney disease)."))
    uacr = p.get("last_uacr_value")
    if uacr is not None and not pd.isna(uacr) and uacr >= UACR_ELEVATED:
        alerts.append(Alert(
            "Info", f"Elevated urine albumin (uACR {uacr:.0f} mg/g)",
            f"Most recent uACR is at or above {UACR_ELEVATED} mg/g (albuminuria).",
            "Confirm with repeat testing and review kidney-protective therapy.",
            "ADA Standards of Care, Sec. 11 (chronic kidney disease)."))

    order = {"High": 0, "Medium": 1, "Info": 2}
    return sorted(alerts, key=lambda a: order[a.priority])
