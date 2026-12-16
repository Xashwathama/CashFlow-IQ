
from eda_common import *
from datetime import datetime

OUT = output_dir("phase_4_2_eda", "final_report")

EXPECTED_FILES = [
    ("Schema inventory",
     "phase_4_1_profiling/schema_inventory/source_schema_inventory.csv"),
    ("Dataset inventory",
     "phase_4_1_profiling/schema_inventory/source_dataset_inventory.csv"),
    ("Missingness review",
     "phase_4_1_profiling/findings_review/missingness_review.csv"),
    ("Numeric distribution review",
     "phase_4_1_profiling/findings_review/numeric_distribution_review.csv"),
    ("Date coverage review",
     "phase_4_1_profiling/findings_review/date_coverage_review.csv"),
    ("Exception register",
     "phase_4_1_profiling/exception_validation/targeted_exception_register.csv"),
    ("Univariate numeric summary",
     "phase_4_2_eda/univariate/numeric_univariate_summary.csv"),
    ("Categorical frequency analysis",
     "phase_4_2_eda/univariate/categorical_frequency_analysis.csv"),
    ("Numeric correlations",
     "phase_4_2_eda/bivariate/numeric_correlations.csv"),
    ("Grouped comparisons",
     "phase_4_2_eda/bivariate/grouped_numeric_comparisons.csv"),
    ("Correlation matrix",
     "phase_4_2_eda/multivariate/correlation_matrix_long.csv"),
    ("Segment profiles",
     "phase_4_2_eda/multivariate/multivariate_segment_profiles.csv"),
    ("Monthly trends",
     "phase_4_2_eda/trend_concentration/monthly_trend_analysis.csv"),
    ("Entity concentration",
     "phase_4_2_eda/trend_concentration/entity_concentration_analysis.csv"),
    ("Skipped trend/concentration analyses",
     "phase_4_2_eda/trend_concentration/trend_concentration_skipped_analysis.csv")
]

inventory = []
for label, relative_path in EXPECTED_FILES:
    path = PROJECT_ROOT / "03_outputs" / relative_path

    if path.exists():
        try:
            df = pd.read_csv(path, low_memory=False)
            inventory.append({
                "deliverable": label,
                "file": relative_path,
                "status": "AVAILABLE",
                "records": len(df),
                "columns": len(df.columns)
            })
        except Exception as exc:
            inventory.append({
                "deliverable": label,
                "file": relative_path,
                "status": f"UNREADABLE: {exc}",
                "records": None,
                "columns": None
            })
    else:
        inventory.append({
            "deliverable": label,
            "file": relative_path,
            "status": "MISSING",
            "records": None,
            "columns": None
        })

inventory_df = pd.DataFrame(inventory)
save_csv(inventory_df, OUT, "eda_deliverable_checklist.csv")

available = int((inventory_df["status"] == "AVAILABLE").sum())
missing = int((inventory_df["status"] == "MISSING").sum())

lines = [
    "# CashFlow IQ — EDA Final Report",
    "",
    f"Generated: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}",
    "",
    "## 1. Deliverable status",
    "",
    f"- Available deliverables: {available}",
    f"- Missing deliverables: {missing}",
    "",
    "| Deliverable | Status | Records |",
    "|---|---|---:|"
]

for _, row in inventory_df.iterrows():
    lines.append(
        f"| {row['deliverable']} | {row['status']} | "
        f"{row['records'] if pd.notna(row['records']) else 'N/A'} |"
    )

lines += [
    "",
    "## 2. Interpretation controls",
    "",
    "- IQR outliers are investigation candidates, not confirmed errors.",
    "- Missing values require business-process interpretation.",
    "- Negative financial values require confirmed sign conventions.",
    "- Cross-currency amounts must not be reconciled without FX evidence.",
    "- Correlation does not establish causation.",
    "- Monthly trends require validated date semantics and reporting grain.",
    "- Concentration shares require a meaningful positive denominator.",
    "- Source extracts must remain unchanged.",
    "",
    "## 3. Required sign-off before KPI engineering",
    "",
    "- Confirm source table grain and join keys.",
    "- Confirm invoice, payment, bill, and transaction date definitions.",
    "- Confirm whether financial amounts are gross, net, or signed.",
    "- Confirm currency treatment and available FX data.",
    "- Resolve or document material AR/AP/ledger exceptions.",
    "- Confirm KPI numerator, denominator, and reporting-period rules.",
    "",
    "## 4. Phase decision",
    "",
    (
        "EDA deliverables are present. Business validation is still required "
        "before KPI engineering."
        if missing == 0 else
        "EDA is incomplete. Generate the missing deliverables before sign-off."
    ),
    "",
    "File availability is not equivalent to business validation."
]

report_path = OUT / "CashFlow_IQ_EDA_Final_Report.md"
report_path.write_text("\n".join(lines), encoding="utf-8")

print(f"\nAvailable: {available}")
print(f"Missing: {missing}")
print(f"Report saved: {report_path}")
