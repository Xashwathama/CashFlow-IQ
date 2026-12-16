
from eda_common import *

OUT = output_dir("phase_4_1_profiling", "exception_validation")
datasets = load_datasets()

exceptions = []

for name, df in datasets.items():
    lower_name = name.lower()

    # Missingness in important business fields
    important_fields = find_columns(
        df, ["invoice_id", "customer_id", "vendor_id",
             "payment_id", "amount", "balance", "date"]
    )

    for col in important_fields:
        count = int(df[col].isna().sum())
        if count:
            exceptions.append({
                "dataset": name,
                "exception_type": "MISSING_VALUE",
                "column": col,
                "record_count": count,
                "severity": "REVIEW",
                "interpretation": "Missing value; business context required"
            })

    # Negative financial values: flag, never assume invalid
    for col in classify_financial_columns(df):
        s = pd.to_numeric(df[col], errors="coerce")
        count = int((s < 0).sum())
        if count:
            exceptions.append({
                "dataset": name,
                "exception_type": "NEGATIVE_FINANCIAL_VALUE",
                "column": col,
                "record_count": count,
                "severity": "REVIEW",
                "interpretation": "Check transaction type and sign convention"
            })

    # Date parsing exceptions
    for col in date_columns(df):
        parsed = safe_datetime(df[col])
        count = int((df[col].notna() & parsed.isna()).sum())
        if count:
            exceptions.append({
                "dataset": name,
                "exception_type": "UNPARSEABLE_DATE",
                "column": col,
                "record_count": count,
                "severity": "REVIEW",
                "interpretation": "Check source format and date semantics"
            })

    # Payment link combinations, where available
    if "payment" in lower_name:
        invoice_col = first_column(df, ["invoice_id"])
        bill_col = first_column(df, ["bill_id", "vendor_bill_id"])

        if invoice_col and bill_col:
            both_missing = df[invoice_col].isna() & df[bill_col].isna()
            invoice_only = df[invoice_col].notna() & df[bill_col].isna()
            bill_only = df[invoice_col].isna() & df[bill_col].notna()
            both_present = df[invoice_col].notna() & df[bill_col].notna()

            for label, mask in [
                ("BOTH_LINKS_MISSING", both_missing),
                ("INVOICE_ONLY", invoice_only),
                ("BILL_ONLY", bill_only),
                ("BOTH_LINKS_PRESENT", both_present)
            ]:
                exceptions.append({
                    "dataset": name,
                    "exception_type": "PAYMENT_LINK_PATTERN",
                    "column": f"{invoice_col} / {bill_col}",
                    "record_count": int(mask.sum()),
                    "severity": "REVIEW",
                    "interpretation": label
                })

result = pd.DataFrame(exceptions)
save_csv(result, OUT, "targeted_exception_register.csv")

print(f"Exception review complete: {len(result)} findings.")
