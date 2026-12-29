# Database design

The project separates three questions. Can the card cover this amount? Which patterns warrant attention? What did the reviewer decide? This makes it possible to inspect a declined payment, an approved payment flagged for review, and a normal payment without changing what happened in the ledger.

## Relationships

```mermaid
erDiagram
    Customers ||--o{ Cards : holds
    Cards ||--o{ CardBlocks : restricts
    MerchantCategories ||--o{ Merchants : groups
    Cards ||--o{ Transactions : receives
    Merchants ||--o{ Transactions : accepts
    Transactions ||--|| TransactionLogs : logs
    Transactions ||--o{ TransactionSignals : triggers
    FraudRules ||--o{ TransactionSignals : identifies
    Transactions ||--o| FraudAlerts : flags
    FraudAlerts ||--o| AlertReviews : resolves
```

There are 11 base tables. The original failed-attempt and daily-summary concepts are views over the ledger. They cannot become stale when a new transaction arrives. The card's available limit is deliberately stored to support a locked, constant-size balance check. The last query in [the reporting script](../sql/analytics.sql) reconciles it against the approved ledger.

## Payment lifecycle

1. `ProcessTransaction` acquires the card row with `SELECT ... FOR UPDATE`. Other requests for that card wait before they inspect history. Existing keys are scoped to the card. The same normalized request returns its original transaction ID through the API. A different payload using that key produces a conflict.
2. `AuthorizePayment` checks customer status, validity dates, time-bounded blocks and available limit. A simulation can also request a decline. Payment status is derived by the database.
3. Three after-insert triggers update credit on approvals, log the outcome and call `EvaluateTransaction`. All effects share one InnoDB transaction. A failed log insert therefore rolls back the payment and its balance update.
4. Each rule contributes at most once per attempt. `TransactionSignals` stores the rule code, point value and observed evidence. The alert stores a capped sum with a generated severity. Changing a rule's weight affects future attempts only.
5. `ReviewAlert` locks the alert. A primary key on `AlertReviews.alert_id` permits only one final review. `ReviewQueue` derives open status from an absent review. A decision never edits the original payment.

## Time, amounts and indexes

- MySQL stores event times as UTC `DATETIME` values. The simulator uses server time. Synthetic fixtures can supply event time in SQL. Earlier events for the same card are rejected so previously evaluated windows stay coherent. Equal timestamps are permitted and ordered by transaction ID.
- The velocity and decline windows include their lower bounds and the current attempt. The spending baseline excludes the current payment and every decline. The spike rule evaluates the attempted amount even if it was declined.
- Amounts use `DECIMAL(12,2)`. The API limits input to two decimal places and the dashboard totals amounts in integer paise. There is one currency and no repayment or reversal path in this example.
- `idx_card_history(card_id, transaction_time, transaction_id)` supports the card equality predicate, time range and deterministic ordering. A separate time index supports recent activity across cards. The request and email keys are already unique indexes.
- `ReviewQueue` keeps one row per alert. For per-rule metrics, join to `SignalDetails`. Avoid summing payment amounts after that join because the same transaction can match multiple rules.

## Rule weights

| Rule | Condition | Points |
| --- | --- | ---: |
| High value | Attempt above ₹1,00,000 | 55 |
| Repeated declines | Third or later decline in ten minutes | 45 |
| Rapid activity | Fourth or later attempt in five minutes | 35 |
| Spending spike | At least ₹5,000 and at least four times the previous 30-day approved mean, with three or more earlier approvals | 35 |
| High-risk merchant | The merchant carries the demo high-risk flag | 25 |
| Payment declined | Any decline | 10 |

A score of zero creates no alert. Scores of 1–29 are low priority, 30–49 are medium and 50–100 are high. The [SQL rules](../sql/fraud_detection.sql) compute the evidence and store the individual contributions before capping the final score at 100.

## Interpreting results

A high score signals a review priority. For example, a ₹2,95,000 attempt that exceeds available credit is declined and can still earn points for its size and departure from historical spending. A reviewer may clear the alert later. The synthetic seed contains two illustrative decisions and no independent ground truth. It cannot establish precision, recall or financial savings.
