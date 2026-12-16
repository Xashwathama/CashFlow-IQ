
from kpi_common import *

OUT = make_output("ap")

ap = load_view("v_ap_supplementary_clean")
vendor_summary = load_view("v_ap_vendor_summary")

require_columns(
    ap,
    [
        "apid", "vendor", "invoice_date", "due_date",
        "amount", "currency", "payment_status", "paid_date"
    ],
    "v_ap_supplementary_clean"
)

df = ap.copy()
df["amount"] = money(df["amount"])
df["invoice_date_parsed"] = parse_date(df["invoice_date"])
df["due_date_parsed"] = parse_date(df["due_date"])
df["paid_date_parsed"] = parse_date(df["paid_date"])
df["status_normalized"] = df["payment_status"].astype(str).str.upper().str.strip()

df["days_past_due_as_of_20260630"] = (
    AS_OF_DATE - df["due_date_parsed"]
).dt.days.clip(lower=0)

df["is_overdue_as_of_20260630"] = (
    df["due_date_parsed"].notna() &
    (df["due_date_parsed"] < AS_OF_DATE) &
    df["status_normalized"].isin(["OPEN", "PARTIAL"])
)

df["open_gross_overdue_amount"] = np.where(
    df["is_overdue_as_of_20260630"] &
    (df["status_normalized"] == "OPEN"),
    df["amount"],
    0
)

df["partial_gross_bill_amount"] = np.where(
    df["is_overdue_as_of_20260630"] &
    (df["status_normalized"] == "PARTIAL"),
    df["amount"],
    0
)

df["paid_date_missing"] = df["paid_date_parsed"].isna()
df["paid_date_status_check"] = np.select(
    [
        df["status_normalized"].eq("PAID") & df["paid_date_missing"],
        df["status_normalized"].isin(["OPEN", "PARTIAL"]) & df["paid_date_missing"],
        df["status_normalized"].eq("PAID") & ~df["paid_date_missing"]
    ],
    [
        "PAID_WITHOUT_PAID_DATE_REVIEW",
        "MISSING_DATE_EXPECTED_FOR_OPEN_OR_PARTIAL",
        "PAID_WITH_DATE"
    ],
    default="OTHER_STATUS_REVIEW"
)

# Currency-separated vendor and overdue summaries.
overdue = (
    df.groupby(["currency", "vendor"], dropna=False)
    .agg(
        overdue_bill_count=("apid", "nunique"),
        open_gross_overdue_amount=("open_gross_overdue_amount", "sum"),
        partial_gross_bill_amount=("partial_gross_bill_amount", "sum")
    )
    .reset_index()
)

overdue["as_of_date"] = AS_OF_DATE.date()
overdue["partial_amount_interpretation"] = (
    "GROSS BILL AMOUNT; NOT REMAINING UNPAID BALANCE"
)

status_summary = (
    df.groupby(["currency", "payment_status"], dropna=False)
    .agg(
        bill_count=("apid", "nunique"),
        gross_bill_amount=("amount", "sum"),
        missing_paid_date_count=("paid_date_missing", "sum")
    )
    .reset_index()
)

# Compare vendor billed totals with the vendor summary by vendor/currency.
require_columns(
    vendor_summary,
    ["vendor", "currency", "bill_count", "total_billed"],
    "v_ap_vendor_summary"
)

detail_vendor = (
    df.groupby(["vendor", "currency"], dropna=False)
    .agg(
        detail_bill_count=("apid", "nunique"),
        detail_total_billed=("amount", "sum")
    )
    .reset_index()
)

vendor_recon = detail_vendor.merge(
    vendor_summary[
        ["vendor", "currency", "bill_count", "total_billed"]
    ],
    on=["vendor", "currency"],
    how="outer",
    indicator=True
)

vendor_recon["bill_count_difference"] = (
    vendor_recon["detail_bill_count"] - vendor_recon["bill_count"]
)
vendor_recon["billed_amount_difference"] = (
    vendor_recon["detail_total_billed"] - vendor_recon["total_billed"]
)
vendor_recon["reconciliation_status"] = np.where(
    (vendor_recon["_merge"] == "both") &
    (vendor_recon["bill_count_difference"] == 0) &
    (vendor_recon["billed_amount_difference"].abs() <= 0.01),
    "MATCH",
    "REVIEW"
)

controls = (
    df.groupby("currency", dropna=False)
    .agg(
        bill_count=("apid", "nunique"),
        total_gross_billed=("amount", "sum"),
        open_gross_overdue=("open_gross_overdue_amount", "sum"),
        partial_gross_overdue=("partial_gross_bill_amount", "sum")
    )
    .reset_index()
)
controls["as_of_date"] = AS_OF_DATE.date()
controls["remaining_payable_available"] = False

exceptions = df[
    (df["paid_date_status_check"] !=
     "MISSING_DATE_EXPECTED_FOR_OPEN_OR_PARTIAL")
].copy()

save(df, OUT, "ap_bill_detail_with_aging.csv")
save(overdue, OUT, "ap_overdue_by_vendor_currency.csv")
save(status_summary, OUT, "ap_status_summary.csv")
save(vendor_recon, OUT, "ap_vendor_summary_reconciliation.csv")
save(controls, OUT, "ap_currency_control_totals.csv")
save(exceptions, OUT, "ap_paid_date_exceptions.csv")

print("\nAP engineering complete.")
print("AP overdue outputs are gross bill exposure, not confirmed remaining payables.")
