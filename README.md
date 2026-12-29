# CardWatch · Credit Card Fraud Detection System

CardWatch simulates card payments, checks available credit and flags suspicious activity for review. MySQL handles each payment and records the evidence behind every alert. A FastAPI dashboard lets an analyst review those decisions.

**[Download ZIP with offline demo](https://github.com/prnv2104/credit-card-fraud-detection-system/archive/refs/heads/main.zip)** · [SQL walkthrough](sql/walkthrough.sql) · [Schema and rules](docs/design.md) · [Setup and tests](docs/setup.md)

Extract the ZIP and open [docs/demo.html](docs/demo.html) in a browser. No installation is needed. Search 203 synthetic payments, inspect 21 alerts and practise reviewing a case. Reloading resets your decisions. The full app also simulates new payments and saves reviews to MySQL.

## Why can an approved payment score 100?

Authorization checks whether a card can cover a payment. The risk score tells an analyst which payments to investigate first. These three examples come from the [sample data](sql/sample_data.sql).

| Merchant | Attempt | Decision | Credit before → after | Risk score |
| --- | ---: | --- | --- | ---: |
| Metro Fuel | ₹2,490 | Approved | ₹2,60,000 → ₹2,57,510 | 0 |
| Pixel Depot | ₹2,95,000 | Declined | ₹2,10,634 → ₹2,10,634 | 100 |
| Nova Tickets | ₹1,12,400 | Approved | ₹2,30,360 → ₹1,17,960 | 100 |

**Try opening Nova Tickets.** The amount exceeded ₹1,00,000 (+55), was more than four times the card’s recent average (+35), and involved a merchant marked high risk (+25). The score is capped at 100. The analyst sees all three reasons under one alert.

## Run the full app

From the project root with Docker Compose v2 installed, run

```bash
docker compose up --build
```

Open the [dashboard](http://127.0.0.1:8000) or [API docs](http://127.0.0.1:8000/docs). Choose **Simulate payment** to try a new transaction. The database initializes on first start. Use `docker compose down` to stop the app and keep the stored data.

Prefer MySQL Workbench? Follow the [SQL setup instructions](docs/setup.md#sql-only), then run [walkthrough.sql](sql/walkthrough.sql) to reproduce the examples above.

## Inside the project

| Area | Implementation |
| --- | --- |
| [Database](sql/schema.sql) | 11 tables with foreign keys, amount checks and unique request keys |
| [Payment processing](sql/procedures.sql) | InnoDB row locks serialize requests for each card. Repeated submissions with the same key and payload debit it once. |
| [Automation](sql/triggers.sql) | Four triggers check the card, update available credit, log attempts and apply [six fraud rules](sql/fraud_detection.sql). |
| [Reporting](sql/analytics.sql) | Ten [views](sql/views.sql), CTEs and window functions support spending reports, case review and balance reconciliation. |
| [Dashboard and API](app) | FastAPI, Python, JavaScript and HTML/CSS provide filters, review notes, CSV export and payment simulation. |

## Verification

The [integration tests](tests/test_integration.py) cover simultaneous payments, retries, competing reviews, rule boundaries and rollback after a forced logging error. [GitHub Actions](https://github.com/prnv2104/credit-card-fraud-detection-system/actions/workflows/mysql.yml) runs the tests on MySQL 8.0.

For a 30-day card-history lookup on 100,000 synthetic rows, the [composite index](sql/indexes.sql) reduced rows read by the scan from **100,000 to 432**. Both plans matched the same 432 rows. [Reproduce the benchmark](sql/benchmark.sql) or [inspect the captured query plans](docs/benchmark.txt).

This is a local portfolio demo using fictional data and hand-set rule weights. The score sets review priority. The demo does not estimate fraud probabilities. Use synthetic inputs only.
