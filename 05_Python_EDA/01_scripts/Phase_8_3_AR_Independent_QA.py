
from pathlib import Path
import pandas as pd

SCRIPT_DIR = Path(__file__).resolve().parent
BASE = SCRIPT_DIR.parent

SOURCE = BASE / "05_phase_8_2_outputs" / (
    "01_AR_invoice_reconciliation_typed.csv"
)

if not SOURCE.exists():
    raise FileNotFoundError(f"Required input missing: {SOURCE}")

OUT = BASE / "06_phase_8_3_outputs"
OUT.mkdir(parents=True, exist_ok=True)

AS_OF = pd.Timestamp("2026-06-30")

df = pd.read_csv(SOURCE)

required = [
    "invoice_id",
    "ar_qualification",
    "open_balance",
    "due_date_parsed",
]

missing = [c for c in required if c not in df.columns]
if missing:
    raise ValueError(f"Missing required columns: {missing}")

df["open_balance"] = pd.to_numeric(
    df["open_balance"], errors="coerce"
)

df["due_date_parsed"] = pd.to_datetime(
    df["due_date_parsed"], errors="coerce"
)

qualified = df[
    df["ar_qualification"].astype(str).str.strip().str.upper()
    == "QUALIFIED"
].copy()

positive = qualified[
    qualified["open_balance"] > 0
].copy()

positive["days_past_due"] = (
    AS_OF - positive["due_date_parsed"]
).dt.days

positive["aging_bucket"] = "NOT DUE"

positive.loc[
    positive["days_past_due"].between(1, 30),
    "aging_bucket"
] = "01-30 DAYS"

positive.loc[
    positive["days_past_due"].between(31, 60),
    "aging_bucket"
] = "31-60 DAYS"

positive.loc[
    positive["days_past_due"].between(61, 90),
    "aging_bucket"
] = "61-90 DAYS"

positive.loc[
    positive["days_past_due"] > 90,
    "aging_bucket"
] = "90+ DAYS"

positive.loc[
    positive["due_date_parsed"].isna(),
    "aging_bucket"
] = "MISSING DUE DATE"

# Independent summary
summary = (
    positive.groupby("aging_bucket", dropna=False)
    .agg(
        invoice_count=("invoice_id", "nunique"),
        customer_count=("invoice_id", "size"),
    )
    .reset_index()
)

summary.to_csv(
    OUT / "QA_independent_AR_aging.csv",
    index=False
)

# Overdue population
overdue = positive[
    positive["days_past_due"] > 0
].copy()

# Save exact invoice-level population for inspection
overdue.to_csv(
    OUT / "QA_independent_overdue_invoices.csv",
    index=False
)

print("\nINDEPENDENT AR VERIFICATION")
print("---------------------------")
print("Qualified rows:", len(qualified))
print("Positive open rows:", len(positive))
print("Unique positive-open invoices:", positive["invoice_id"].nunique())
print("Overdue rows:", len(overdue))
print("Unique overdue invoices:", overdue["invoice_id"].nunique())
print("\nAGING SUMMARY")
print(summary.to_string(index=False))

print("\nDUPLICATE INVOICE CHECK")
print(
    "Duplicate positive-open invoice IDs:",
    positive["invoice_id"].duplicated().sum()
)

print("\nMISSING DUE DATES")
print(
    "Positive-open records with missing due dates:",
    positive["due_date_parsed"].isna().sum()
)

print("\nOUTPUTS SAVED TO:", OUT)
