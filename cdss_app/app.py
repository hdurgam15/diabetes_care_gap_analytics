"""
app.py: Diabetes Care Gap CDSS (Clinical Decision Support System)
---------------------------------------------------------------------
A rule-based, point-of-care tool. It has two views:
  * Panel overview  : how many patients have open alerts, which alerts are
                      most common, and a prioritized patient worklist
  * Patient chart   : one patient's diabetes care status and guideline-
                      based alerts, similar in concept to a best-practice
                      alert in an EHR

All data is synthetic (Synthea). Not for clinical use.

Run locally (in the project folder):
    streamlit run cdss_app/app.py
"""

from datetime import date, timedelta
from html import escape
from pathlib import Path

import altair as alt
import pandas as pd
import streamlit as st

from cdss_rules import (A1C_GOAL, A1C_INTERVAL_AT_GOAL, A1C_INTERVAL_NOT_AT_GOAL,
                        EYE_EXAM_INTERVAL, KIDNEY_INTERVAL, evaluate_patient)

DATA_FILE = Path(__file__).parent / "data" / "v_cdss_patient_summary.csv"
DATE_COLS = ["birth_date", "diabetes_onset_date", "last_visit_date", "last_a1c_date",
             "last_egfr_date", "last_uacr_date", "last_eye_exam_date"]

st.set_page_config(page_title="Diabetes Care Gap CDSS", page_icon="🩺", layout="wide")

# ---------------------------------------------------------------------
# Styling
# ---------------------------------------------------------------------
st.markdown("""
<style>
@import url('https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&display=swap');

html, body, [class*="css"], .stMarkdown, .stText { font-family: 'Inter', sans-serif; }
[data-testid="stAppDeployButton"], .stDeployButton { display: none; }
.block-container { padding-top: 3.2rem; max-width: 1280px; }
[data-testid="stSidebar"] { background: #f4f7fb; border-right: 1px solid #e3e8ef; }

.banner {
  background: linear-gradient(120deg, #0f3d5e 0%, #1b6f8f 100%);
  color: #fff; border-radius: 14px; padding: 22px 28px; margin-bottom: 22px;
}
.banner h1 { color: #fff; font-size: 1.7rem; font-weight: 700; margin: 0 0 4px 0; padding: 0; }
.banner p  { color: #d6e7f2; margin: 0; font-size: 0.95rem; }

.kpi {
  background: #fff; border: 1px solid #e3e8ef; border-radius: 12px;
  padding: 16px 18px; box-shadow: 0 1px 2px rgba(16,24,40,.04); height: 100%;
}
.kpi .label { color: #5b6b7f; font-size: 0.82rem; font-weight: 500; text-transform: uppercase;
              letter-spacing: .03em; }
.kpi .value { font-size: 2rem; font-weight: 700; color: #102a43; line-height: 1.2; margin-top: 4px; }
.kpi .sub   { color: #7b8794; font-size: 0.82rem; }
.kpi.high   { border-top: 4px solid #d64545; }
.kpi.medium { border-top: 4px solid #e8a33d; }
.kpi.ok     { border-top: 4px solid #2f9e6e; }
.kpi.total  { border-top: 4px solid #1b6f8f; }

.card {
  background: #fff; border: 1px solid #e3e8ef; border-radius: 12px;
  padding: 18px 20px; margin-bottom: 16px; box-shadow: 0 1px 2px rgba(16,24,40,.04);
}
.card h3 { font-size: 1.02rem; font-weight: 600; color: #102a43; margin: 0 0 12px 0; padding: 0; }

.patient-head { display: flex; justify-content: space-between; align-items: flex-start; gap: 16px; }
.patient-name { font-size: 1.7rem !important; font-weight: 700; color: #102a43; line-height: 1.25; }
.patient-meta { color: #52606d; font-size: 0.93rem; margin-top: 4px; }
.mrn { color: #7b8794; font-size: 0.8rem; font-family: monospace; }

.pill { display: inline-block; white-space: nowrap; padding: 3px 11px; border-radius: 999px; font-size: 0.78rem;
        font-weight: 600; margin-right: 6px; margin-top: 4px; }
.pill.high   { background: #fde8e8; color: #b42318; }
.pill.medium { background: #fdf1dc; color: #9a5b0b; }
.pill.info   { background: #e3effb; color: #175cd3; }
.pill.ok     { background: #e3f6ec; color: #1f7a52; }

.alert {
  border-radius: 10px; padding: 14px 16px; margin-bottom: 12px;
  border: 1px solid #e3e8ef; border-left-width: 6px; background: #fff;
}
.alert.high   { border-left-color: #d64545; background: #fffafa; }
.alert.medium { border-left-color: #e8a33d; background: #fffcf6; }
.alert.info   { border-left-color: #3b82c4; background: #f8fbff; }
.alert .title { font-weight: 600; color: #102a43; font-size: 0.98rem; }
.alert .detail { color: #52606d; font-size: 0.9rem; margin-top: 4px; }
.alert .action { color: #102a43; font-size: 0.9rem; margin-top: 8px; }
.alert .source { color: #7b8794; font-size: 0.78rem; margin-top: 6px; font-style: italic; }

.uptodate { border-radius: 10px; padding: 18px; background: #f1faf5; border: 1px solid #bfe6d1;
            color: #1f7a52; font-weight: 600; }

table.care { width: 100%; border-collapse: collapse; font-size: 0.9rem; }
table.care th { text-align: left; color: #5b6b7f; font-weight: 600; font-size: 0.78rem;
                text-transform: uppercase; letter-spacing: .03em; padding: 8px 6px;
                border-bottom: 1px solid #e3e8ef; }
table.care td { white-space: nowrap; padding: 10px 6px; border-bottom: 1px solid #f0f3f7; color: #243b53; }
table.care tr:last-child td { border-bottom: none; }

.footer { color: #7b8794; font-size: 0.8rem; text-align: center; margin-top: 28px;
          padding-top: 14px; border-top: 1px solid #e3e8ef; }
</style>
""", unsafe_allow_html=True)


# ---------------------------------------------------------------------
# Data and helpers
# ---------------------------------------------------------------------
@st.cache_data
def load_data() -> pd.DataFrame:
    df = pd.read_csv(DATA_FILE)
    for col in DATE_COLS:
        df[col] = pd.to_datetime(df[col], errors="coerce").dt.date
    df["label"] = df["patient_name"] + "  (" + df["patient_id"].str[:8] + ")"
    return df.sort_values("patient_name").reset_index(drop=True)


@st.cache_data
def evaluate_panel(df: pd.DataFrame, as_of: date) -> pd.DataFrame:
    """Run the rules for every patient once and summarize the results."""
    rows = []
    for _, r in df.iterrows():
        alerts = evaluate_patient(r.to_dict(), as_of)
        n_high = sum(a.priority == "High" for a in alerts)
        n_med = sum(a.priority == "Medium" for a in alerts)
        rows.append({
            "label": r["label"],
            "Patient": r["patient_name"],
            "Age": (as_of - r["birth_date"]).days // 365,
            "Sex": r["gender"],
            "High": n_high,
            "Medium": n_med,
            "Info": sum(a.priority == "Info" for a in alerts),
            "Top alert": alerts[0].title if alerts else "Up to date",
            "titles": [a.title for a in alerts],
            "status": "High" if n_high else ("Medium" if n_med else "Up to date"),
        })
    return pd.DataFrame(rows)


def missing(v) -> bool:
    return v is None or pd.isna(v)


def fmt_date(d) -> str:
    return "Not on file" if missing(d) else d.strftime("%b %d, %Y")


def age_of(birth: date, as_of: date) -> int:
    return (as_of - birth).days // 365


def kpi(label: str, value: str, sub: str, kind: str) -> str:
    return (f'<div class="kpi {kind}"><div class="label">{label}</div>'
            f'<div class="value">{value}</div><div class="sub">{sub}</div></div>')


def care_row(service: str, last, value: str, interval_days: int, as_of: date) -> str:
    """One row of the care status table: last done, next due and a status pill."""
    if missing(last):
        due, status = "Now", '<span class="pill high">Never done</span>'
    else:
        next_due = last + timedelta(days=interval_days)
        due = next_due.strftime("%b %d, %Y")
        status = ('<span class="pill ok">Up to date</span>' if next_due >= as_of
                  else '<span class="pill medium">Overdue</span>')
    return (f"<tr><td><b>{service}</b></td><td>{fmt_date(last)}</td><td>{value}</td>"
            f"<td>{due}</td><td>{status}</td></tr>")


df = load_data()
data_extract_date = max(d for d in df["last_visit_date"] if not missing(d))

# ---------------------------------------------------------------------
# Sidebar
# ---------------------------------------------------------------------
with st.sidebar:
    st.markdown("### 🩺 Diabetes Care Gap CDSS")
    st.caption("Rule-based clinical decision support")
    as_of = st.date_input("Evaluate care as of", value=data_extract_date,
                          help="Defaults to the data extract date (latest visit in the data).")
    choice = st.selectbox("Open a patient chart", df["label"], index=None,
                          placeholder="Search by name...", key="patient")
    if choice is not None:
        st.button("← Back to panel overview", use_container_width=True,
                  on_click=lambda: st.session_state.update(patient=None))
    st.divider()
    st.markdown(
        "**Alert levels**  \n"
        '<span class="pill high">High</span> care overdue or out of range  \n'
        '<span class="pill medium">Medium</span> screening due  \n'
        '<span class="pill info">Info</span> result to review',
        unsafe_allow_html=True)
    st.divider()
    st.caption(f"{len(df):,} living patients with diabetes · Synthetic Synthea data · "
               "Not for clinical use")

panel = evaluate_panel(df, as_of)

# =====================================================================
# VIEW 1: Panel overview
# =====================================================================
if choice is None:
    st.markdown(
        '<div class="banner"><h1>Diabetes Care Gap Dashboard</h1>'
        f'<p>Population panel · Care evaluated as of {as_of:%B %d, %Y} · '
        'ADA Standards of Care & HEDIS-based rules</p></div>', unsafe_allow_html=True)

    n = len(panel)
    n_high = int((panel["status"] == "High").sum())
    n_med = int((panel["status"] == "Medium").sum())
    n_ok = int((panel["status"] == "Up to date").sum())
    c1, c2, c3, c4 = st.columns(4)
    c1.markdown(kpi("Patients on panel", f"{n:,}", "Living, diagnosed diabetes", "total"),
                unsafe_allow_html=True)
    c2.markdown(kpi("High-priority alert", f"{n_high:,}", f"{n_high / n:.0%} of panel", "high"),
                unsafe_allow_html=True)
    c3.markdown(kpi("Screening due", f"{n_med:,}", f"{n_med / n:.0%} of panel", "medium"),
                unsafe_allow_html=True)
    c4.markdown(kpi("Fully up to date", f"{n_ok:,}", f"{n_ok / n:.0%} of panel", "ok"),
                unsafe_allow_html=True)
    st.write("")

    left, right = st.columns([1.05, 1])
    with left, st.container(border=True):
        st.markdown("##### Most common open alerts")
        counts = (panel.explode("titles").dropna(subset=["titles"])["titles"]
                  .str.replace(r" \(.*\)|\s\d+(\.\d+)?%.*", "", regex=True)
                  .value_counts().head(6).rename_axis("Alert").reset_index(name="Patients"))
        chart = (alt.Chart(counts).mark_bar(cornerRadiusEnd=4, color="#1b6f8f")
                 .encode(x=alt.X("Patients:Q", title="Patients"),
                         y=alt.Y("Alert:N", sort="-x", title=None, axis=alt.Axis(labelLimit=260)),
                         tooltip=["Alert", "Patients"])
                 .properties(height=240))
        st.altair_chart(chart, use_container_width=True)
    with right, st.container(border=True):
        st.markdown("##### Panel status")
        status = pd.DataFrame({"Status": ["High-priority alert", "Screening due", "Up to date"],
                               "Patients": [n_high, n_med, n_ok]})
        donut = (alt.Chart(status).mark_arc(innerRadius=62)
                 .encode(theta="Patients:Q",
                         color=alt.Color("Status:N", legend=alt.Legend(orient="bottom", title=None),
                                         scale=alt.Scale(domain=status["Status"].tolist(),
                                                         range=["#d64545", "#e8a33d", "#2f9e6e"])),
                         tooltip=["Status", "Patients"])
                 .properties(height=240))
        st.altair_chart(donut, use_container_width=True)

    with st.container(border=True):
        st.markdown("##### Priority worklist")
        st.caption("Patients ranked by open alerts. Click a row to open the patient's chart.")
        worklist = (panel[panel["status"] != "Up to date"]
                    .sort_values(["High", "Medium", "Info"], ascending=False)
                    .reset_index(drop=True))
        st.session_state["worklist_labels"] = worklist["label"].tolist()

        def open_from_worklist():
            rows = st.session_state["worklist"].selection.rows
            if rows:
                st.session_state["patient"] = st.session_state["worklist_labels"][rows[0]]

        st.dataframe(worklist[["Patient", "Age", "Sex", "High", "Medium", "Info", "Top alert"]],
                     hide_index=True, use_container_width=True, height=360,
                     key="worklist", on_select=open_from_worklist, selection_mode="single-row",
                     column_config={
                         "High": st.column_config.NumberColumn("🔴 High", width="small"),
                         "Medium": st.column_config.NumberColumn("🟠 Medium", width="small"),
                         "Info": st.column_config.NumberColumn("🔵 Info", width="small"),
                     })

# =====================================================================
# VIEW 2: Patient chart
# =====================================================================
else:
    p = df.loc[df["label"] == choice].iloc[0].to_dict()
    alerts = evaluate_patient(p, as_of)
    counts = {k: sum(a.priority == k for a in alerts) for k in ("High", "Medium", "Info")}
    pills = "".join(f'<span class="pill {k.lower()}">{v} {k}</span>'
                    for k, v in counts.items() if v) or '<span class="pill ok">No open alerts</span>'
    sex = "Female" if p["gender"] == "F" else "Male"

    st.markdown(f"""
    <div class="card">
      <div class="patient-head">
        <div>
          <div class="patient-name">{escape(p['patient_name'])}</div>
          <div class="patient-meta">{age_of(p['birth_date'], as_of)} y/o {sex} ·
             DOB {fmt_date(p['birth_date'])} · Diabetes since {fmt_date(p['diabetes_onset_date'])} ·
             Last visit {fmt_date(p['last_visit_date'])}</div>
          <div class="mrn">Patient ID {escape(p['patient_id'])}</div>
        </div>
        <div style="text-align:right">{pills}</div>
      </div>
    </div>""", unsafe_allow_html=True)

    left, right = st.columns([1, 1.05])

    with left, st.container(border=True):
        st.markdown("##### Clinical decision support alerts")
        if not alerts:
            st.markdown('<div class="uptodate">✅ All recommended diabetes care is up to date.</div>',
                        unsafe_allow_html=True)
        for a in alerts:
            icon = {"High": "🔴", "Medium": "🟠", "Info": "🔵"}[a.priority]
            st.markdown(f"""
            <div class="alert {a.priority.lower()}">
              <div class="title">{icon} {escape(a.title)}</div>
              <div class="detail">{escape(a.detail)}</div>
              <div class="action"><b>Recommended action:</b> {escape(a.recommendation)}</div>
              <div class="source">{escape(a.guideline)}</div>
            </div>""", unsafe_allow_html=True)

    with right:
        a1c = p["last_a1c_value"]
        a1c_interval = (A1C_INTERVAL_AT_GOAL if not missing(a1c) and a1c < A1C_GOAL
                        else A1C_INTERVAL_NOT_AT_GOAL)
        rows = "".join([
            care_row("A1C", p["last_a1c_date"],
                     "" if missing(a1c) else f"{a1c:.1f}%", a1c_interval, as_of),
            care_row("Eye exam", p["last_eye_exam_date"], "", EYE_EXAM_INTERVAL, as_of),
            care_row("eGFR", p["last_egfr_date"],
                     "" if missing(p["last_egfr_value"]) else f"{p['last_egfr_value']:.0f}",
                     KIDNEY_INTERVAL, as_of),
            care_row("Urine albumin", p["last_uacr_date"],
                     "" if missing(p["last_uacr_value"]) else f"{p['last_uacr_value']:.0f} mg/g",
                     KIDNEY_INTERVAL, as_of),
        ])
        st.markdown(f"""
        <div class="card"><h3>Diabetes care status</h3>
          <table class="care">
            <tr><th>Service</th><th>Last</th><th>Result</th><th>Next due</th><th>Status</th></tr>
            {rows}
          </table>
        </div>""", unsafe_allow_html=True)

        st.markdown("""
        <div class="card"><h3>Reference ranges</h3>
          <table class="care">
            <tr><td>A1C goal (many adults)</td><td>&lt; 7%</td></tr>
            <tr><td>A1C poor control (HEDIS)</td><td>&gt; 9%</td></tr>
            <tr><td>eGFR reduced kidney function</td><td>&lt; 60 mL/min/1.73m²</td></tr>
            <tr><td>uACR albuminuria</td><td>≥ 30 mg/g</td></tr>
          </table>
        </div>""", unsafe_allow_html=True)

st.markdown('<div class="footer">Synthetic Synthea data for academic demonstration only · '
            'Rules based on the ADA Standards of Care in Diabetes and HEDIS diabetes measures · '
            'INFO-B 691 Capstone, Indiana University Indianapolis</div>', unsafe_allow_html=True)
