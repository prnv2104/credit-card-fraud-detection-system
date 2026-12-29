# CardWatch | Credit Card Fraud Detection System

A MySQL project that follows a simulated credit card payment from authorization to analyst review. FastAPI exposes the stored procedures to a browser dashboard. All cardholders and transactions are synthetic.

A payment can be approved **and** flagged. For example, the seeded ₹1,12,400 Nova Tickets purchase fits the available credit, but it triggers the high-value, spending-spike and merchant-risk rules. The analyst sees the three reasons, a score of 100 and a place to record a decision.

## Run locally

From the repository root with Docker Compose v2 installed, run

```bash
docker compose up --build
```

Open [CardWatch](http://127.0.0.1:8000) or the [interactive API docs](http://127.0.0.1:8000/docs). The database initializes on the first start. The web port is bound to localhost and the database is internal to Compose.

Use `docker compose down` to stop the app. The named volume retains your reviews. To try a **fresh** seed alongside a stopped copy, use `docker compose -p cardwatch_fresh up --build`. SQL initialization scripts only run against an empty volume.

For MySQL Workbench, the MySQL CLI or a Python environment, see [local setup](docs/setup.md). The new schema uses `CreditCardFraudDemo` and leaves the original `CreditCardFraudDB` alone.

## Demonstrate the SQL in MySQL Workbench

After [database setup](docs/setup.md), open [walkthrough.sql](walkthrough.sql) as the database owner and execute the complete script. The queries are read-only. The first result follows three payments from the sample data.

| Merchant | Amount | Payment result | Available credit before → after | Risk points |
| --- | ---: | --- | --- | ---: |
| Metro Fuel | ₹2,490 | Approved | ₹2,60,000 → ₹2,57,510 | 0 |
| Pixel Depot | ₹2,95,000 | Declined | ₹2,10,634 → ₹2,10,634 | 100 |
| Nova Tickets | ₹1,12,400 | Approved | ₹2,30,360 → ₹1,17,960 | 100 |

Credit is calculated separately for each card. Each row shows the balance at the time of that purchase. The walkthrough uses a common table expression and a window function to reconstruct the balance from all previous approvals, then displays the alert evidence, customer spending, schema objects and index columns.

## Three-minute walkthrough

1. **Inspect an alert.** The review queue opens with the highest scores. Select Nova Tickets and compare the amount with the cardholder's 30-day average. Select Pixel Depot to see a purchase declined for insufficient credit.
2. **Simulate a payment.** Choose Rahul Sharma's active card and enter ₹1,25,000 at Cartlane. On a fresh seed the payment is approved, reduces available credit and creates an alert. Try the blocked card ending in 8136 to compare.
3. **Review a case.** Choose *Clear alert* or *Confirm fraud* and explain your decision. Look under *Reviewed* after reloading. The review records an outcome without moving money.
4. **Explore the rules.** Select a hit count to inspect all matching alerts, including reviewed ones. Export the filtered rows as CSV.

| Fresh seed | Result |
| --- | ---: |
| Attempts across seven days | 203 |
| Approved / declined | 192 / 11 |
| Approved spend | ₹5,77,546 |
| Alerts / open / high-priority open | 21 / 19 / 4 |
| Rule matches | 27 |

The small charts show the most recent seven active UTC dates. Totals cover the whole demo history. Open counts reflect the current review state grouped by payment date.

## What the database does

```mermaid
flowchart TD
    A["Submit payment"] --> B["Lock card and check request key"]
    B -->|Same payload| C["Return original ID"]
    B -->|Different payload on same key| D["Reject conflict"]
    B -->|New key| E["Check status, validity and credit"]
    E -->|Approved| F["Deduct amount"]
    E -->|Declined| G["Keep credit unchanged"]
    F --> H["Log attempt and apply six rules"]
    G --> H
    H -->|Any match| I["Store evidence and one alert"]
    H -->|No matches| J["Commit"]
    I --> J
    I -.-> K["Analyst reviews after commit"]
```

The write procedure holds an InnoDB card lock while it checks retries, inserts the transaction and runs the triggers. An error rolls back the balance, log and alert together. Each review locks its alert and can only be recorded once.

| Rule | Condition for this card | Points |
| --- | --- | ---: |
| High value | Attempt above ₹1,00,000 | 55 |
| Repeated declines | Third or later decline in 10 minutes | 45 |
| Rapid activity | Fourth or later attempt in 5 minutes | 35 |
| Spending spike | At least ₹5,000 and at least 4× the previous 30-day approved mean, with 3+ earlier approvals | 35 |
| High-risk merchant | Merchant carries the demo high-risk flag | 25 |
| Payment declined | Any decline | 10 |

Each match stores its evidence and points. The total is capped at 100. Low covers 1–29, medium 30–49 and high 50–100. Zero produces no alert. Scores are hand-set priorities for investigating synthetic events. There is no trained model or measured fraud-detection accuracy.

## Verification

The [integration suite](tests/test_integration.py) exercises MySQL and the API, including concurrency, retries, card limits, rollback, rule boundaries and review conflicts. The [benchmark](tools/benchmark.sql) uses a temporary 100,000-row table to compare the same history lookup with and without a composite index.

| MySQL 8.0.46 query plan | Rows read by scan | Matching rows |
| --- | ---: | ---: |
| Full table scan | 100,000 | 432 |
| Index range scan | 432 | 432 |

See [the captured query plans](docs/benchmark.txt) and [test instructions](docs/setup.md#run-the-tests). These numbers describe this synthetic query only.

## Repository guide

| Area | Files |
| --- | --- |
| Tables and indexes | [schema.sql](schema.sql), [indexes.sql](indexes.sql) |
| Transaction and risk logic | [procedures.sql](procedures.sql), [triggers.sql](triggers.sql), [fraud_detection.sql](fraud_detection.sql) |
| Seed and setup | [sample_data.sql](sample_data.sql), [setup.sql](setup.sql) |
| Read models and reports | [views.sql](views.sql), [analytics.sql](analytics.sql) |
| API and dashboard | [app](app), [compose.yaml](compose.yaml) |
| Design decisions | [Database design](docs/design.md) |
| Original MySQL Workbench screenshots | [Historical examples](docs/legacy) |

**Scope.** This is a local, single-analyst portfolio project. The new schema stores only card display suffixes. Never enter actual card data. There is no login, gateway integration, repayment workflow or production monitoring. The UI loads the full synthetic history into memory.
