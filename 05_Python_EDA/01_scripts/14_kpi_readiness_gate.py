
from pathlib import Path
import pandas as pd

PROJECT_ROOT = Path(__file__).resolve().parents[1]

BASE = (
    PROJECT_ROOT / "03_outputs" / "phase_5_kpi_engineering"
    / "source_mapping"
)

DECISION_FILE = BASE / "kpi_mapping_decisions.csv"
SCHEMA_FILE = (
    PROJECT_ROOT / "03_outputs" / "phase_4_1_profiling"
    / "schema_inventory" / "source_schema_inventory.csv"
)

if not DECISION_FILE.exists():
    raise FileNotFoundError("Run 13_kpi_source_mapping.py first.")

if not SCHEMA_FILE.exists():
    raise FileNotFoundError("Schema inventory is missing.")

decisions = pd.read_csv(DECISION_FILE).fillna("")
schema = pd.read_csv(SCHEMA_FILE)

schema_pairs = set(
    zip(schema["dataset"].astype(str), schema["column"].astype(str))
)

results = []

for kpi, group in decisions.groupby("kpi"):
    problems = []

    for _, row in group.iterrows():
        dataset = str(row["confirmed_dataset"]).strip()
        column = str(row["confirmed_column"]).strip()

        if not dataset or not column:
            problems.append(f"Unmapped: {row['required_concept']}")
            continue

        if (dataset, column) not in schema_pairs:
            problems.append(
                f"Invalid source reference: {dataset}.{column}"
            )

        for flag in [
            "business_definition_confirmed",
            "grain_confirmed",
            "currency_rule_confirmed"
        ]:
            if str(row[flag]).strip().upper() != "YES":
                problems.append(
                    f"{row['required_concept']}: {flag} not confirmed"
                )

        if str(row["approval_status"]).strip().upper() != "APPROVED":
            problems.append(
                f"{row['required_concept']}: approval pending"
            )

    results.append({
        "kpi": kpi,
        "required_concepts": len(group),
        "readiness_status": "READY_FOR_DEFINITION_REVIEW"
            if not problems else "BLOCKED",
        "issue_count": len(problems),
        "issues": " | ".join(problems)
    })

result = pd.DataFrame(results)
result.to_csv(BASE / "kpi_readiness_report.csv", index=False)

print("\nKPI readiness results:")
print(result.to_string(index=False))
print(f"\nSaved: {BASE / 'kpi_readiness_report.csv'}")
