
from pathlib import Path
import pandas as pd
import re

PROJECT_ROOT = Path(__file__).resolve().parents[1]

SCHEMA_FILE = (
    PROJECT_ROOT / "03_outputs" / "phase_4_1_profiling"
    / "schema_inventory" / "source_schema_inventory.csv"
)

OUT = (
    PROJECT_ROOT / "03_outputs" / "phase_5_kpi_engineering"
    / "source_mapping"
)
OUT.mkdir(parents=True, exist_ok=True)

if not SCHEMA_FILE.exists():
    raise FileNotFoundError(
        f"Run 05_schema_inventory.py first. Missing: {SCHEMA_FILE}"
    )

schema = pd.read_csv(SCHEMA_FILE)

def norm(value):
    return re.sub(r"[^a-z0-9]+", "_", str(value).lower()).strip("_")

# These are candidate patterns, not approved business definitions.
CONCEPTS = {
    "customer_identifier": [r"customer_id"],
    "vendor_identifier": [r"vendor_id"],
    "invoice_identifier": [r"invoice_id"],
    "bill_identifier": [r"bill_id", r"vendor_bill_id"],
    "payment_identifier": [r"payment_id"],
    "invoice_date": [r"^invoice_date$", r"^issue_date$"],
    "due_date": [r"^due_date$"],
    "paid_date": [r"^paid_date$", r"^payment_date$"],
    "payment_date": [r"^payment_date$", r"^paid_date$"],
    "transaction_date": [r"^transaction_date$"],
    "sales_amount": [r"sales.*amount", r"invoice.*amount", r"^amount$"],
    "outstanding_amount": [r"outstanding", r"open_balance"],
    "payment_amount": [r"payment.*amount", r"paid_amount"],
    "receipt_amount": [r"receipt", r"collection.*amount"],
    "bill_amount": [r"bill.*amount", r"vendor.*amount"],
    "purchase_amount": [r"purchase.*amount"],
    "inventory_value": [r"inventory", r"stock.*value"],
    "cogs": [r"cost_of_goods_sold", r"^cogs$"],
    "cash_amount": [r"cash.*amount", r"bank.*amount"],
    "operating_cash_flow": [r"operating_cash_flow"],
    "currency": [r"currency", r"currency_code"],
    "account_identifier": [r"account_id"],
    "adjustment_amount": [r"adjustment_amount"],
    "adjustment_date": [r"adjustment_date"],
    "customer_segment": [r"segment"],
    "invoice_status": [r"invoice_status", r"status"],
    "payment_status": [r"payment_status", r"status"]
}

candidate_rows = []

for _, row in schema.iterrows():
    column = str(row["column"])
    column_norm = norm(column)

    for concept, patterns in CONCEPTS.items():
        if any(re.search(pattern, column_norm) for pattern in patterns):
            candidate_rows.append({
                "concept": concept,
                "dataset": row["dataset"],
                "column": column,
                "pandas_dtype": row["pandas_dtype"],
                "null_percentage": row["null_percentage"],
                "unique_values": row["unique_values"],
                "mapping_status": "CANDIDATE_NOT_CONFIRMED"
            })

candidates = pd.DataFrame(candidate_rows)

if candidates.empty:
    candidates = pd.DataFrame(columns=[
        "concept", "dataset", "column", "pandas_dtype",
        "null_percentage", "unique_values", "mapping_status"
    ])

candidates.to_csv(OUT / "kpi_column_candidates.csv", index=False)

kpi_requirements = {
    "AR_Overdue_Receivables": [
        "invoice_identifier", "due_date", "outstanding_amount"
    ],
    "DSO": [
        "outstanding_amount", "sales_amount", "invoice_date"
    ],
    "AP_Overdue_Payables": [
        "bill_identifier", "due_date", "outstanding_amount"
    ],
    "DPO": [
        "outstanding_amount", "purchase_amount"
    ],
    "DIO": [
        "inventory_value", "cogs"
    ],
    "Cash_Conversion_Cycle": [
        "DSO", "DIO", "DPO"
    ],
    "Operating_Cash_Flow": [
        "operating_cash_flow"
    ],
    "Cash_Movement": [
        "transaction_date", "cash_amount", "account_identifier"
    ],
    "Customer_Collection_Performance": [
        "customer_identifier", "payment_date", "receipt_amount"
    ]
}

decision_rows = []

for kpi, concepts in kpi_requirements.items():
    for concept in concepts:
        matches = candidates[candidates["concept"] == concept]

        decision_rows.append({
            "kpi": kpi,
            "required_concept": concept,
            "candidate_datasets": "; ".join(
                matches["dataset"].dropna().astype(str).unique()
            ),
            "candidate_columns": "; ".join(
                matches["column"].dropna().astype(str).unique()
            ),
            "confirmed_dataset": "",
            "confirmed_column": "",
            "business_definition_confirmed": "NO",
            "grain_confirmed": "NO",
            "currency_rule_confirmed": "NO",
            "approval_status": "PENDING_REVIEW",
            "review_notes": ""
        })

decisions = pd.DataFrame(decision_rows)
decisions.to_csv(OUT / "kpi_mapping_decisions.csv", index=False)

print("KPI source mapping candidate scan complete.")
print(f"Candidate matches: {len(candidates)}")
print(f"Mapping decisions required: {len(decisions)}")
print(f"Output folder: {OUT}")
