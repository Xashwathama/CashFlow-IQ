
from kpi_common import *

OUT = make_output("quality_validation")

checks = []

def record(check, domain, status, observed, expected, note):
    checks.append({
        "check": check,
        "domain": domain,
        "status": status,
        "observed": observed,
        "expected": expected,
        "note": note
    })

# AR
ar = load_view("v_ar_snapshot_20260630")
record(
    "AR invoice uniqueness",
    "AR",
    "PASS" if ar["invoice_id"].is_unique else "FAIL",
    int(ar["invoice_id"].nunique()),
    len(ar),
    "Snapshot invoice_id should be unique at invoice grain."
)

negative_ar = int((money(ar["outstanding_balance"]) < 0).sum())
record(
    "AR negative balances",
    "AR",
    "REVIEW" if negative_ar else "PASS",
    negative_ar,
    0,
    "Negative balances are retained separately; may represent credits or overpayments."
)

ar_difference = (
    money(ar["invoice_amount"]) -
    money(ar["applied_amount"]) -
    money(ar["outstanding_balance"])
)
ar_failures = int((ar_difference.abs() > 0.01).sum())
record(
    "AR balance arithmetic",
    "AR",
    "PASS" if ar_failures == 0 else "REVIEW",
    ar_failures,
    0,
    "Invoice amount minus applied amount compared with outstanding balance."
)

# AP
ap = load_view("v_ap_supplementary_clean")
record(
    "AP bill identifier uniqueness",
    "AP",
    "PASS" if ap["apid"].is_unique else "FAIL",
    int(ap["apid"].nunique()),
    len(ap),
    "apid should be unique at supplementary bill grain."
)

ap_status = ap["payment_status"].astype(str).str.upper().str.strip()
paid_missing = int(
    ((ap_status == "PAID") & ap["paid_date"].isna()).sum()
)
record(
    "AP paid status missing paid date",
    "AP",
    "REVIEW" if paid_missing else "PASS",
    paid_missing,
    0,
    "Open/partial missing paid dates are not treated as errors."
)

ap_unknown = int((~ap_status.isin(["PAID", "OPEN", "PARTIAL"])).sum())
record(
    "AP unknown statuses",
    "AP",
    "REVIEW" if ap_unknown else "PASS",
    ap_unknown,
    0,
    "Confirm any status values outside PAID, OPEN, PARTIAL."
)

# Ledger
bank = load_view("v_fli_bank_statement_clean")
bank_review = int(
    bank["sign_check"].astype(str).str.upper()
    .str.contains("INCONSISTENT|REVIEW", regex=True).sum()
)
record(
    "Bank sign exceptions",
    "BANK",
    "REVIEW" if bank_review else "PASS",
    bank_review,
    0,
    "Do not infer operating cash flow until sign conventions are confirmed."
)

adjustments = load_view("v_fli_adjustment_clean")
negative_adjustments = int(
    (money(adjustments["adjustment_amount"]) < 0).sum()
)
record(
    "Negative adjustments",
    "ADJUSTMENTS",
    "REVIEW" if negative_adjustments else "PASS",
    negative_adjustments,
    0,
    "Negative values require business sign interpretation."
)

payments = load_view("v_fli_payment_clean")
both_links = int(
    (payments["invoice_id"].notna() & payments["bill_id"].notna()).sum()
)
unassigned = int(
    (payments["invoice_id"].isna() & payments["bill_id"].isna()).sum()
)
record(
    "Dual-linked payments",
    "PAYMENTS",
    "REVIEW" if both_links else "PASS",
    both_links,
    0,
    "Do not count full payment amount against both linked documents."
)
record(
    "Unassigned payments",
    "PAYMENTS",
    "REVIEW" if unassigned else "PASS",
    unassigned,
    0,
    "Payment has neither invoice nor bill link."
)

# Currency coverage controls
record(
    "AR currency dimension",
    "AR",
    "BLOCKED",
    "Not present",
    "Required for cross-currency aggregation",
    "AR snapshot schema has no currency field."
)

record(
    "DIO source coverage",
    "WORKING_CAPITAL",
    "BLOCKED",
    "No inventory value or COGS source in supplied schema",
    "Inventory and COGS",
    "DIO cannot be calculated from current extracts."
)

record(
    "Operating cash flow definition",
    "CASH_FLOW",
    "BLOCKED",
    "Sign convention/category mapping unconfirmed",
    "Validated operating inflows and outflows",
    "Raw bank movements are diagnostics only."
)

result = pd.DataFrame(checks)
save(result, OUT, "kpi_quality_checklist.csv")

summary = (
    result.groupby(["domain", "status"])
    .size()
    .reset_index(name="check_count")
)
save(summary, OUT, "kpi_quality_status_summary.csv")

print("\nKPI quality validation:")
print(summary.to_string(index=False))
print("\nFAIL checks:", int((result["status"] == "FAIL").sum()))
print("REVIEW checks:", int((result["status"] == "REVIEW").sum()))
print("BLOCKED checks:", int((result["status"] == "BLOCKED").sum()))
