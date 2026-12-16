
import getpass
import pandas as pd
from sqlalchemy import create_engine
from sqlalchemy.engine import URL

views = [
    "v_ar_customer_summary",
    "v_ar_aging_summary",
    "v_ar_invoice_clean",
    "v_ap_vendor_summary",
    "v_ap_supplementary_clean",
    "v_fli_account_summary",
    "v_fli_payment_clean"
]

url = URL.create(
    "mysql+pymysql",
    username="root",
    password=getpass.getpass("MySQL password: "),
    host="localhost",
    port=3306,
    database="cashflow_iq"
)

engine = create_engine(url)

for view in views:
    try:
        df = pd.read_sql(f"SELECT * FROM `{view}` LIMIT 5", engine)
        print(f"\n{'=' * 65}")
        print(f"VIEW: {view}")
        print("COLUMNS:", df.columns.tolist())
        print("SAMPLE:")
        print(df.head(3).to_string(index=False))
    except Exception as e:
        print(f"\n{view}: ERROR - {e}")

engine.dispose()
