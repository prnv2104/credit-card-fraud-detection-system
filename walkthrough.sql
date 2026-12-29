-- CardWatch | Run after setup as the demo database owner.
-- This walkthrough only reads data. Running it again never creates a payment.
USE CreditCardFraudDemo;

-- 1. Did the payment go through? Did it also raise an alert?
-- Compute the running balance BEFORE filtering to three examples.
-- The demo starts with full credit and has no refunds or repayments.
WITH ledger AS (
    SELECT t.transaction_id, t.card_id, t.request_id, t.status, t.amount,
           IF(t.status='SUCCESS', t.amount, 0) AS debit,
           c.credit_limit - SUM(IF(t.status='SUCCESS', t.amount, 0)) OVER (
               PARTITION BY t.card_id
               ORDER BY t.transaction_time, t.transaction_id
               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           ) AS credit_after
    FROM Transactions t
    JOIN Cards c USING (card_id)
)
SELECT l.request_id AS example, d.merchant_name, l.amount, l.status,
       l.credit_after + l.debit AS credit_before, l.credit_after,
       COALESCE(q.risk_score, 0) AS risk_points,
       COALESCE(q.review_status, 'NO ALERT') AS analyst_status,
       g.action AS logged_result
FROM ledger l
JOIN CustomerTransactions d USING (transaction_id)
JOIN TransactionLogs g USING (transaction_id)
LEFT JOIN ReviewQueue q USING (transaction_id)
WHERE (l.card_id=6 AND l.request_id IN ('day-0-5','multi'))
   OR (l.card_id=4 AND l.request_id='over-limit')
ORDER BY l.transaction_id;

-- 2. How can one alert have three reasons? The points are capped at 100.
SELECT q.alert_id, s.label AS matched_rule, s.points, s.evidence,
       SUM(s.points) OVER (PARTITION BY q.alert_id) AS raw_points,
       q.risk_score AS final_points
FROM Transactions t JOIN ReviewQueue q USING (transaction_id)
JOIN SignalDetails s USING (transaction_id)
WHERE t.card_id=6 AND t.request_id='multi'
ORDER BY s.points DESC, s.rule_code;

-- 3. Did the declined payment change the customer's total spend?
-- Compare the two totals for customer 4. The procedure should match the approved sum.
SELECT SUM(amount) AS attempted_inr, SUM(IF(status='SUCCESS',amount,0)) AS approved_inr
FROM CustomerTransactions WHERE customer_id=4;
CALL CustomerTotalSpending(4);

-- 4. Inspect the actual tables and automation installed in this schema.
SELECT table_name AS base_table FROM information_schema.tables
WHERE table_schema=DATABASE() AND table_type='BASE TABLE' ORDER BY table_name;
SELECT routine_name AS stored_procedure FROM information_schema.routines
WHERE routine_schema=DATABASE() AND routine_type='PROCEDURE' ORDER BY routine_name;
SELECT trigger_name, action_timing, event_manipulation, event_object_table
FROM information_schema.triggers WHERE trigger_schema=DATABASE()
ORDER BY action_timing, action_order;
SELECT table_name AS reporting_view FROM information_schema.views
WHERE table_schema=DATABASE() ORDER BY table_name;

-- 5. Check the columns of the index used for card history.
-- For the 100,000-row comparison, run tools/benchmark.sql separately.
SELECT index_name, seq_in_index, column_name
FROM information_schema.statistics
WHERE table_schema=DATABASE() AND table_name='Transactions' AND index_name='idx_card_history'
ORDER BY seq_in_index;
