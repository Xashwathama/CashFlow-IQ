
import pandas as pd
from sqlalchemy import create_engine, text
from sqlalchemy.engine import URL
from getpass import getpass

# Database configuration
DB_HOST = "localhost"
DB_PORT = 3306
DB_NAME = "cashflow_iq"

DB_USER = input("Enter MySQL username: ").strip()
DB_PASSWORD = getpass("Enter MySQL password: ")

# Create connection
connection_url = URL.create(
    drivername="mysql+pymysql",
    username=DB_USER,
    password=DB_PASSWORD,
    host=DB_HOST,
    port=DB_PORT,
    database=DB_NAME
)

engine = create_engine(
    connection_url,
    pool_pre_ping=True
)

# Verify connection
with engine.connect() as connection:
    database = connection.execute(
        text("SELECT DATABASE()")
    ).scalar()

    print("Connected database:", database)

print("CashFlow IQ connection successful!")
