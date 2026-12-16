
from kpi_common import *

OUT = make_output("project_closeout")

# KPI status based on currently available evidence.
kpis = pd.DataFrame([
    {
        "kpi": "AR Aging",
        "status": "CALCULABLE_WITH_LIMITATION",
        "source": "v_ar_snapshot_20260630",
        "limitation": "Snapshot has no currency field."
    },
    {
        "kpi": "Overdue AR",
        "status": "CALCULABLE_WITH_LIMITATION",
        "source": "v_ar_snapshot_20260630",
        "limitation": "Positive outstanding and days past due used; negative balances separate."
    },
    {
        "kpi": "Customer AR Concentration",
        "status": "CALCULABLE_WITH_LIMITATION",
        "source": "v_ar_snapshot_20260630",
        "limitation": "Concentration is not currency-normalized."
    },
    {
        "kpi": "AP Overdue Gross Exposure",
        "status": "CALCULABLE_WITH_LIMITATION",
        "source": "v_ap_supplementary_clean",
        "limitation": "Partial bill amount is gross, not remaining unpaid amount; currency partitioned."
    },
    {
        "kpi": "Vendor Billed Concentration",
        "status": "CALCULABLE_WITH_LIMITATION",
        "source": "v_ap_supplementary_clean",
        "limitation": "Currency partitioned; vendor identity is text field."
    },
    {
        "kpi": "DSO",
        "status": "BLOCKED",
        "source": "AR invoice and sales data",
        "limitation": "Revenue basis, period alignment, and AR currency are not established."
    },
    {
        "kpi": "DPO",
        "status": "BLOCKED",
        "source": "AP bills and payment data",
        "limitation": "Remaining payable and denominator/period basis are not established."
    },
    {
        "kpi": "DIO",
        "status": "BLOCKED",
        "source": "Not present in supplied schema",
        "limitation": "Inventory balance and COGS source not identified."
    },
    {
        "kpi": "Cash Conversion Cycle",
        "status": "BLOCKED",
        "source": "DSO, DIO, DPO",
        "limitation": "Depends on blocked component KPIs."
    },
    {
        "kpi": "Operating Cash Flow",
        "status": "BLOCKED",
        "source": "v_fli_bank_statement_clean",
        "limitation": "Bank sign conventions and operating/non-operating classification unconfirmed."
    },
    {
        "kpi": "Cash Movement Diagnostics",
        "status": "CALCULABLE_WITH_LIMITATION",
        "source": "v_fli_bank_statement_clean",
        "limitation": "Raw signed amounts by currency/account/type; not operating cash flow."
    },
    {
        "kpi": "Payment Allocation",
        "status": "BLOCKED",
        "source": "v_fli_payment_clean",
        "limitation": "Dual-linked payments cannot be safely allocated from available fields."
    }
])

save(kpis, OUT, "kpi_status_register.csv")

# Inventory of major deliverables.
paths = [
    OUTPUT_ROOT / "ar/ar_control_totals.csv",
    OUTPUT_ROOT / "ap/ap_currency_control_totals.csv",
    OUTPUT_ROOT / "cash_ledger/bank_movement_by_account_currency_type.csv",
    OUTPUT_ROOT / "reconciliation/working_capital_reconciliation_results.csv",
    OUTPUT_ROOT / "reconciliation/blocked_reconciliation_register.csv",
    OUTPUT_ROOT / "quality_validation/kpi_quality_checklist.csv",
    OUTPUT_ROOT / "powerbi_exports/fact_ar_invoice_snapshot.csv",
    OUTPUT_ROOT / "powerbi_exports/fact_ap_bill.csv",
    OUTPUT_ROOT / "powerbi_exports/fact_bank_transaction_diagnostics.csv",
    OUTPUT_ROOT / "powerbi_exports/fact_financial_adjustment.csv",
    OUTPUT_ROOT / "powerbi_exports/fact_payment_linkage.csv",
    OUTPUT_ROOT / "powerbi_exports/dim_customer.csv",
    OUTPUT_ROOT / "powerbi_exports/dim_vendor.csv",
    OUTPUT_ROOT / "powerbi_exports/dim_date.csv"
]

inventory = file_inventory(paths)
save(inventory, OUT, "project_deliverable_inventory.csv")

available = int((inventory["status"] == "AVAILABLE").sum())
missing = int((inventory["status"] == "MISSING").sum())

lines = [
    "# CashFlow IQ — KPI Engineering Handover",
    "",
    f"As-of date: {AS_OF_DATE.date()}",
    "",
    "## KPI status",
    "",
    "| KPI | Status | Limitation |",
    "|---|---|---|"
]

for _, row in kpis.iterrows():
    lines.append(
        f"| {row['kpi']} | {row['status']} | {row['limitation']} |"
    )

lines += [
    "",
    "## Deliverable inventory",
    "",
    f"- Available outputs: {available}",
    f"- Missing outputs: {missing}",
    "",
    "## Methodology controls",
    "",
    "- Source extracts are not modified.",
    "- AR negative balances are reported separately from positive receivables.",
    "- AP partial bill gross amounts are not represented as remaining payables.",
    "- AP amounts are partitioned by currency.",
    "- AR currency is unavailable in the snapshot extract.",
    "- Bank movements are raw diagnostics, not operating cash flow.",
    "- Adjustment sign conventions are not inferred.",
    "- Dual-linked payments are not allocated twice.",
    "- Cross-currency reconciliation is not performed without FX evidence.",
    "",
    "## Outstanding decisions",
    "",
    "1. Confirm AR currency and currency attribution.",
    "2. Confirm the DSO revenue basis and period alignment.",
    "3. Obtain AP paid amount or remaining payable balance for partial bills.",
    "4. Confirm DPO denominator and payment timing basis.",
    "5. Obtain inventory balances and COGS for DIO.",
    "6. Confirm bank sign conventions and operating activity classification.",
    "7. Resolve payment allocation rules for dual-linked payments.",
    "",
    "## Power BI guidance",
    "",
    "- Keep AR and AP facts separate.",
    "- Preserve currency in AP, bank, adjustment, and payment tables.",
    "- Use dimension tables only for validated one-to-many relationships.",
    "- Do not publish blocked KPIs as completed metrics.",
    "",
    "## Sign-off",
    "",
    "This handover documents engineering outputs and unresolved limitations.",
    "It is not a financial statement or an audited cash flow reconciliation."
]

report = OUT / "CashFlow_IQ_KPI_Engineering_Handover.md"
report.write_text("\n".join(lines), encoding="utf-8")

print(f"\nAvailable deliverables: {available}")
print(f"Missing deliverables: {missing}")
print(f"KPI handover saved: {report}")
