# Setup and verification

## SQL only

Run all terminal commands from the repository root. The SQL files live under [sql](../sql). Use MySQL 8.0.18 or later in the 8.0 series with InnoDB. The benchmark uses `EXPLAIN ANALYZE`. The sample database is separate from the earlier project and should be empty at first installation.

Open the MySQL CLI and run the setup once.

```bash
mysql -u root -p
```

```sql
SOURCE sql/setup.sql
USE CreditCardFraudDemo;
SHOW FULL TABLES;
SOURCE sql/walkthrough.sql
SELECT * FROM ReviewQueue ORDER BY risk_score DESC, alert_id DESC;
CALL GetCustomerTransactions(1);
CALL CustomerTotalSpending(1);
CALL HighValueTransactionsReport(100000);
SOURCE sql/analytics.sql
SOURCE sql/benchmark.sql
```

For MySQL Workbench, execute each file in the order below, in the same connection. Stop if an error occurs. `SOURCE` is a MySQL CLI command.

1. `sql/schema.sql`
2. `sql/indexes.sql`
3. `sql/fraud_detection.sql`
4. `sql/views.sql`
5. `sql/procedures.sql`
6. `sql/triggers.sql`
7. `sql/sample_data.sql`
8. `sql/walkthrough.sql` for the guided examples
9. `sql/analytics.sql` for the reports

If the demo already exists, inspect it before running any initialization scripts. There is no automatic reset, no migration of old rows, and no need to reapply the rules to seeded transactions.

### Try a safe retry

Run these statements in an independent session with autocommit enabled. The procedures manage their own transactions.

```sql
USE CreditCardFraudDemo;
CALL ProcessTransaction(1,'demo-key-100',1,125000.00,NULL,'Delhi','ONLINE',FALSE);
CALL ProcessTransaction(1,'demo-key-100',1,125000.00,NULL,'Delhi','ONLINE',FALSE);

SELECT transaction_id,status,amount FROM Transactions
WHERE card_id=1 AND request_id='demo-key-100';

SELECT a.alert_id,a.risk_score,s.label,s.points,s.evidence
FROM ReviewQueue a JOIN SignalDetails s USING(transaction_id)
JOIN Transactions t USING(transaction_id)
WHERE t.card_id=1 AND t.request_id='demo-key-100';
```

There should be one payment. Changing the amount with that same request key should return a conflict. The last argument simulates a decline. The fifth argument is normally `NULL` so the server assigns UTC time.

## Python app with a local MySQL installation

Complete SQL setup first. From the MySQL CLI use the following script to create a new local demo account on MySQL 8.0.18+. Stop if the account exists. The script prints a generated password once. It grants read access to the dashboard views, rule catalogue and request lookup columns, plus permission to execute the two write procedures.

```sql
SOURCE sql/local_account.sql
```

The Compose setup creates its own account and permissions inside the database container.

From the repository root use Python 3.12. On Windows PowerShell, the following prompts for the database password without placing it in shell history.

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
$env:DB_PASSWORD = [System.Net.NetworkCredential]::new("", (Read-Host "Demo password" -AsSecureString)).Password
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

On macOS or Linux with Bash, use

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
read -rs -p "Demo password " DB_PASSWORD
export DB_PASSWORD
python -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

Open [the dashboard](http://127.0.0.1:8000). Defaults are `DB_HOST=127.0.0.1`, `DB_PORT=3306` and `DB_USER=review_app`. For Compose the optional variable `DEMO_DB_PASSWORD` sets the demo user's password before first initialization.

### API examples

Use [the interactive API](http://127.0.0.1:8000/docs) to try these operations. Write requests use JSON. All money values in read responses are decimal strings.

| Method | Path | Purpose |
| --- | --- | --- |
| GET | `/api/dashboard` | Consistent snapshot of the synthetic portfolio |
| POST | `/api/transactions` | Simulate an attempt and return its ID |
| POST | `/api/alerts/{alert_id}/review` | Record a final outcome with a note |

A payment request can contain the following fields.

```json
{
  "request_id": "example-1002",
  "card_id": 1,
  "merchant_id": 8,
  "amount": "1200.00",
  "city": "Delhi",
  "payment_mode": "ONLINE",
  "simulate_failure": false
}
```

Use an open alert ID from `/api/dashboard` to submit a decision.

```json
{"outcome":"CLEARED","note":"The demo customer confirmed the booking."}
```

The API returns 404 for an unknown entity, 409 for a conflicting retry or completed case, and 422 for invalid input. A declined payment is a recorded outcome, so a successful simulation returns HTTP 200 even when the card was blocked.

## Run the tests

Use a disposable local MySQL instance. The test user needs permission to create and drop its own test database, create routines, views and triggers, and read and write the fixture. The limited application account cannot perform this setup. Install the `mysql` CLI on your path. Use the Python environment above with `DB_USER` and `DB_PASSWORD` set to your **test** credentials.

```bash
python -m pip install -r requirements-test.txt
python -m unittest -v tests.test_integration
```

The suite reserves a random `CardWatchTest_…` schema, executes the same SQL files as setup, runs the reports and removes only that schema. The workflow in `.github/workflows/mysql.yml` runs against a disposable MySQL service.

### Reproduce the index comparison

Use `SOURCE sql/benchmark.sql` from the CLI with the demo database selected. The script generates 100,000 synthetic rows for 100 cards in a temporary InnoDB table. It applies the same date range and card ID twice. One query ignores the index and the other lets the optimizer choose.

Read the **actual rows** from the table scan or index range scan at the bottom of each plan. The aggregate outputs one row in both plans. MySQL 8.0.46 read 100,000 versus 432 rows in [the captured run](benchmark.txt). Plan costs are estimates. Wall-clock timings vary by hardware and cache state.

## Regenerate the offline demo

Before changing a freshly seeded database, run `python -m tools.export_demo` using the app environment. It writes `CardWatch.html` in the current directory. It embeds the current synthetic snapshot, including case notes, so use only an untouched demo database. The checked-in [offline demo](demo.html) comes from the same export. To update it, verify that all rows are synthetic and copy the new file to `docs/demo.html`. The HTML supports search, filters, CSV export and temporary practice decisions. Reloading discards those decisions. Simulating new payments requires the live server.
