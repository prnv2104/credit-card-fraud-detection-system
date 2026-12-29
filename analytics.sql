USE CreditCardFraudDemo;
-- 1. Approved spend per customer, with ties and a deterministic display order.
WITH spend AS (
    SELECT customer_id,first_name,last_name,SUM(amount) AS total_spent
    FROM CustomerTransactions WHERE status='SUCCESS'
    GROUP BY customer_id,first_name,last_name
)
SELECT spend.*,ROW_NUMBER() OVER (ORDER BY total_spent DESC,customer_id) AS display_order,
       RANK() OVER (ORDER BY total_spent DESC) AS spend_rank,
       DENSE_RANK() OVER (ORDER BY total_spent DESC) AS spend_tier
FROM spend ORDER BY display_order;

-- 2. Keep declined amounts out of revenue and ticket size.
SELECT merchant_id,merchant_name,COUNT(*) AS attempts,
       SUM(IF(status='SUCCESS',amount,0)) AS revenue,
       ROUND(AVG(IF(status='SUCCESS',amount,NULL)),2) AS average_approved,
       ROUND(100*AVG(status='FAILED'),2) AS decline_pct
FROM CustomerTransactions GROUP BY merchant_id,merchant_name ORDER BY revenue DESC;

-- 3. Alert workload per day. A multi-rule alert is counted once.
WITH days AS (
    SELECT DATE(t.transaction_time) AS day_utc, COUNT(*) AS attempts,COUNT(a.alert_id) AS flags,
           SUM(IF(t.status='SUCCESS',t.amount,0)) AS approved_spend
    FROM Transactions t LEFT JOIN FraudAlerts a USING(transaction_id)
    GROUP BY DATE(t.transaction_time)
)
SELECT days.*,ROUND(100*flags/attempts,2) AS flagged_pct,
       flags-LAG(flags) OVER (ORDER BY day_utc) AS change_from_previous_active_day
FROM days ORDER BY day_utc;

-- 4. Per-rule outcomes, excluding unresolved cases from the denominator.
SELECT s.rule_code,COUNT(*) AS hits,COUNT(r.alert_id) AS reviewed,
       ROUND(100*SUM(r.outcome='FRAUD')/NULLIF(COUNT(r.alert_id),0),2) AS fraud_pct_of_reviewed
FROM TransactionSignals s JOIN FraudAlerts a USING(transaction_id)
LEFT JOIN AlertReviews r USING(alert_id) GROUP BY s.rule_code ORDER BY hits DESC;

-- 5. Card ledger with a stable order for simultaneous events.
SELECT card_id,transaction_time,transaction_id,amount,status,
       SUM(IF(status='SUCCESS',amount,0)) OVER (
         PARTITION BY card_id ORDER BY transaction_time,transaction_id ROWS UNBOUNDED PRECEDING
       ) AS cumulative_approved
FROM Transactions ORDER BY card_id,transaction_time,transaction_id;

-- 6–10. Portfolio cuts and reconciliation. The last query should return no rows.
SELECT transaction_id,amount,city FROM SuccessfulTransactions ORDER BY amount DESC,transaction_id LIMIT 5;
SELECT city,SUM(amount) AS approved_spend FROM SuccessfulTransactions GROUP BY city ORDER BY approved_spend DESC;
SELECT payment_mode,status,COUNT(*) AS attempts FROM Transactions GROUP BY payment_mode,status;
SELECT severity,review_status,COUNT(*) AS cases FROM ReviewQueue GROUP BY severity,review_status;
SELECT c.card_id,c.credit_limit,c.available_limit,COALESCE(SUM(t.amount),0) AS approved
FROM Cards c LEFT JOIN SuccessfulTransactions t USING(card_id)
GROUP BY c.card_id,c.credit_limit,c.available_limit
HAVING c.credit_limit-c.available_limit<>approved;
