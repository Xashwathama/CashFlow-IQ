from pathlib import Path
from decimal import Decimal, ROUND_HALF_UP
import ast
import csv
import importlib.util
import json
import re
import zipfile


ROOT = Path(__file__).resolve().parents[2]
CHECKS = []


def check(name, passed, detail=""):
    CHECKS.append((name, "PASS" if passed else "FAIL", detail))


def review(name, detail=""):
    CHECKS.append((name, "REVIEW", detail))


def read_csv(relative_path):
    with open(ROOT / relative_path, "r", encoding="utf-8-sig", newline="") as file:
        return list(csv.DictReader(file))


required = [
    "README.md",
    ".gitignore",
    "LICENSE",
    "requirements.txt",
    "06_PowerBI/CashFlow-IQ_Final.pbix",
    "06_PowerBI/CashFlow-IQ_Final.pdf",
    "01_SQL/README.md",
    "05_Python_EDA/README.md",
    "02_Source_Data/README.md",
    "03_Data_Quality/README.md",
    "04_Cleaned_Data/README.md",
    "05_Python_EDA/05_phase_8_2_outputs/25_phase_8_2_validation_report.csv",
    "05_Python_EDA/06_phase_8_3_outputs/15_phase_8_3_validation_report.csv",
    "08_Portfolio_Package/02_Documentation/01_Project_Overview.md",
    "08_Portfolio_Package/02_Documentation/02_Technical_Architecture.md",
    "08_Portfolio_Package/02_Documentation/03_Data_Dictionary.md",
    "08_Portfolio_Package/02_Documentation/04_Analytical_Methodology.md",
    "08_Portfolio_Package/02_Documentation/05_Data_Quality_and_Validation.md",
    "08_Portfolio_Package/02_Documentation/06_PowerBI_User_Guide.md",
    "08_Portfolio_Package/02_Documentation/07_Reproducibility_Guide.md",
    "08_Portfolio_Package/06_Interview_Preparation/PROJECT_INTERVIEW_GUIDE.md",
    "08_Portfolio_Package/04_Validation_Evidence/FINAL_PROJECT_QA_REPORT.md",
    "08_Portfolio_Package/05_Project_Summary/CODE_QUALITY_AUDIT.md",
    "08_Portfolio_Package/05_Project_Summary/CHANGELOG.md",
    "08_Portfolio_Package/05_Project_Summary/FINAL_HANDOFF.md",
    "06_PowerBI/README.md",
    "08_Portfolio_Package/05_Project_Summary/GITHUB_INCLUSION_EXCLUSION_REPORT.md",
]

for relative_path in required:
    check("required file " + relative_path, (ROOT / relative_path).exists())

phase82 = read_csv(
    "05_Python_EDA/05_phase_8_2_outputs/25_phase_8_2_validation_report.csv"
)
check("phase 8.2 validation rows", len(phase82) == 12, str(len(phase82)))
check(
    "phase 8.2 PASS count",
    sum(row["status"] == "PASS" for row in phase82) == 11,
)
check(
    "phase 8.2 LIMITATION count",
    sum(row["status"] == "LIMITATION" for row in phase82) == 1,
)

phase83 = read_csv(
    "05_Python_EDA/06_phase_8_3_outputs/15_phase_8_3_validation_report.csv"
)
check("phase 8.3 validation rows", len(phase83) == 17, str(len(phase83)))
check("phase 8.3 all PASS", all(row["status"] == "PASS" for row in phase83))

sql_files = list((ROOT / "01_SQL").rglob("*.sql"))
check("SQL script count", len(sql_files) == 21, str(len(sql_files)))
check("old SQL folder absent", not (ROOT / "04_SQL").exists())
check("local virtual environment absent", not (ROOT / ".venv").exists())
check("local editor settings absent", not (ROOT / ".vscode").exists())
check("archive folder absent", not (ROOT / "07_Archive").exists())
check("cleanup records absent", not (ROOT / "08_Portfolio_Package/07_Cleanup_Records").exists())
check("PBIP project absent", not (ROOT / "06_PowerBI/pbip").exists())

for directory in ["02_Source_Data", "03_Data_Quality", "04_Cleaned_Data"]:
    check("organized folder " + directory, (ROOT / directory).exists())

csv_counts = {
    "05_Python_EDA/05_phase_8_2_outputs/01_AR_invoice_reconciliation_typed.csv": 30965,
    "05_Python_EDA/05_phase_8_2_outputs/03_AR_qualified_only.csv": 6621,
    "05_Python_EDA/05_phase_8_2_outputs/04_AR_restricted_records.csv": 24344,
    "05_Python_EDA/05_phase_8_2_outputs/21_AP_currency_status_summary.csv": 15,
    "05_Python_EDA/05_phase_8_2_outputs/22_AP_vendor_summary.csv": 75,
    "05_Python_EDA/05_phase_8_2_outputs/23_AP_payment_timing_by_currency.csv": 5,
    "05_Python_EDA/06_phase_8_3_outputs/02_AR_collection_priority_queue.csv": 950,
    "05_Python_EDA/06_phase_8_3_outputs/03_AR_customer_priority_count_analysis.csv": 295,
    "05_Python_EDA/06_phase_8_3_outputs/05_DimCustomer_Qualified.csv": 300,
    "05_Python_EDA/06_phase_8_3_outputs/06_DimDate.csv": 582,
    "05_Python_EDA/06_phase_8_3_outputs/08_AR_qualified_exception_register.csv": 124,
    "05_Python_EDA/06_phase_8_3_outputs/11_FactAR_Qualified_PowerBI.csv": 6621,
}

for relative_path, expected in csv_counts.items():
    rows = read_csv(relative_path)
    check(
        "CSV row count " + relative_path,
        len(rows) == expected,
        f"actual={len(rows)}, expected={expected}",
    )

source = read_csv(
    "05_Python_EDA/05_phase_8_2_outputs/01_AR_invoice_reconciliation_typed.csv"
)
qualified = read_csv(
    "05_Python_EDA/05_phase_8_2_outputs/03_AR_qualified_only.csv"
)
restricted = read_csv(
    "05_Python_EDA/05_phase_8_2_outputs/04_AR_restricted_records.csv"
)
fact = read_csv(
    "05_Python_EDA/06_phase_8_3_outputs/11_FactAR_Qualified_PowerBI.csv"
)
queue = read_csv(
    "05_Python_EDA/06_phase_8_3_outputs/02_AR_collection_priority_queue.csv"
)
customers = read_csv(
    "05_Python_EDA/06_phase_8_3_outputs/05_DimCustomer_Qualified.csv"
)
dates = read_csv(
    "05_Python_EDA/06_phase_8_3_outputs/06_DimDate.csv"
)

check(
    "source unique invoice IDs",
    len({row["invoice_id"] for row in source}) == 30965,
)
check(
    "qualified unique invoice IDs",
    len({row["invoice_id"] for row in qualified}) == 6621,
)
check(
    "qualified + restricted reconcile",
    len(qualified) + len(restricted) == len(source),
)
check(
    "fact unique invoice IDs",
    len({row["invoice_id"] for row in fact}) == 6621,
)
check(
    "queue unique invoice IDs",
    len({row["invoice_id"] for row in queue}) == 950,
)
check(
    "customer dimension unique",
    len({row["customer_id"] for row in customers}) == 300,
)
check(
    "date dimension unique",
    len({row["date_key"] for row in dates}) == 582,
)

positive_open = sum(row["balance_position"] == "POSITIVE_OPEN" for row in fact)
overdue = sum(row["overdue_flag"].lower() == "true" for row in fact)
p1 = sum(row["collection_priority"] == "P1" for row in fact)
check("positive-open count", positive_open == 1393, str(positive_open))
check("overdue count", overdue == 950, str(overdue))
check("P1 count", p1 == 582, str(p1))

aging = {
    bucket: sum(row["aging_bucket"] == bucket for row in fact)
    for bucket in ["NOT DUE", "01-30 DAYS", "31-60 DAYS", "61-90 DAYS", "90+ DAYS"]
}
expected_aging = {
    "NOT DUE": 443,
    "01-30 DAYS": 191,
    "31-60 DAYS": 126,
    "61-90 DAYS": 51,
    "90+ DAYS": 582,
}
check("aging bucket benchmark", aging == expected_aging, str(aging))

ap = read_csv(
    "05_Python_EDA/05_phase_8_2_outputs/21_AP_currency_status_summary.csv"
)
status = {
    label: sum(
        int(row["invoice_count"])
        for row in ap
        if row["status_normalized"] == label
    )
    for label in ["PAID", "OPEN", "PARTIAL"]
}
check(
    "AP status counts",
    status == {"PAID": 257, "OPEN": 267, "PARTIAL": 276},
    str(status),
)
check(
    "AP total count",
    sum(int(row["invoice_count"]) for row in ap) == 800,
)
gross = sum(Decimal(row["gross_invoice_amount"]) for row in ap)
check(
    "AP gross face value",
    gross.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
    == Decimal("2087522.29"),
    str(gross),
)
paid_rate = Decimal(status["PAID"]) / Decimal(800) * Decimal(100)
check(
    "AP paid rate",
    paid_rate.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
    == Decimal("32.13"),
    str(paid_rate),
)
late = read_csv(
    "05_Python_EDA/05_phase_8_2_outputs/23_AP_payment_timing_by_currency.csv"
)
check(
    "AP late invoice count",
    sum(int(row["late_invoice_count"]) for row in late) == 0,
)

syntax_errors = []
for python_file in (ROOT / "05_Python_EDA").rglob("*.py"):
    try:
        ast.parse(python_file.read_text(encoding="utf-8-sig"))
    except Exception as error:
        syntax_errors.append(f"{python_file}: {error}")
check("Python syntax", len(syntax_errors) == 0, str(syntax_errors))

missing_modules = [
    module
    for module in [
        "pandas",
        "numpy",
        "matplotlib",
        "seaborn",
        "sqlalchemy",
        "pymysql",
        "openpyxl",
    ]
    if importlib.util.find_spec(module) is None
]
review(
    "Python imports available",
    "The current validation runner cannot access the WindowsApps package environment; "
    f"missing in runner={missing_modules}",
)

readme = (ROOT / "README.md").read_text(encoding="utf-8")
image_refs = re.findall(r"!\[[^\]]*\]\(([^)]+)\)", readme)
missing_refs = [ref for ref in image_refs if not (ROOT / ref).exists()]
check("README relative image refs", len(missing_refs) == 0, str(missing_refs))

gitignore = (ROOT / ".gitignore").read_text(encoding="utf-8")
for pattern in [
    ".venv/",
    "venv/",
    "__pycache__/",
    "*.py[cod]",
    ".env",
    "*.log",
    "*.tmp",
    "02_Source_Data/",
    "04_Cleaned_Data/",
    "*.pbix",
    "*.pdf",
]:
    check("gitignore pattern " + pattern, pattern in gitignore)

credential_matches = []
for candidate in ROOT.rglob("*"):
    if (
        not candidate.is_file()
        or candidate.suffix.lower() not in {".py", ".sql", ".md", ".txt", ".json", ".ini", ".toml", ".yaml", ".yml"}
        or ".venv" in candidate.parts
    ):
        continue
    text = candidate.read_text(encoding="utf-8-sig", errors="ignore")
    if re.search(
        r'(password\s*=\s*["\'][^"\']+["\'])|(api[_-]?key\s*=\s*["\'][^"\']+["\'])|(mysql\+pymysql://[^"\s]+:[^"\s]+@)',
        text,
        re.I,
    ):
        credential_matches.append(str(candidate))
check("credential scan", len(credential_matches) == 0, str(credential_matches))

page_names = []
with zipfile.ZipFile(ROOT / "06_PowerBI/CashFlow-IQ_Final.pbix") as archive:
    for name in archive.namelist():
        if name.endswith("/page.json"):
            page_names.append(json.loads(archive.read(name)).get("displayName"))

expected_pages = {
    "01 - AP Intelligence",
    "02 - AR Overview",
    "03 - Collection Priority",
    "04 - Customer Intelligence",
    "05 - Data Quality & Exceptions",
    "06 - Validation & Certification",
    "TT - AR Aging",
    "TT - Collection Priority",
    "TT - Customer Intelligence",
    "DT - Customer Details",
    "DT - Invoice Details",
}
check("PBIX page metadata", set(page_names) == expected_pages, str(page_names))

for pdf_name in [
    "06_PowerBI/CashFlow-IQ_Final.pdf",
]:
    check(
        "PDF header " + pdf_name,
        (ROOT / pdf_name).read_bytes().startswith(b"%PDF-"),
    )

empty_dirs = []
for directory in ROOT.rglob("*"):
    if (
        directory.is_dir()
        and ".venv" not in directory.parts
        and ".git" not in directory.parts
        and not any(directory.iterdir())
    ):
        empty_dirs.append(str(directory))
check("no unexplained empty folders", len(empty_dirs) == 0, str(empty_dirs))

for name, status, detail in CHECKS:
    print(f"{status} | {name} | {detail}")

passed = sum(status == "PASS" for _, status, _ in CHECKS)
failed = sum(status == "FAIL" for _, status, _ in CHECKS)
print(f"SUMMARY | PASS={passed} FAIL={failed} TOTAL={len(CHECKS)}")
