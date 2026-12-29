USE CreditCardFraudDemo;

CREATE VIEW SuccessfulTransactions AS SELECT * FROM Transactions WHERE status='SUCCESS';
CREATE VIEW FailedTransactions AS SELECT * FROM Transactions WHERE status='FAILED';
CREATE VIEW FailedAttempts AS
    SELECT transaction_id,card_id,transaction_time AS attempt_time,city AS location,decline_reason
    FROM FailedTransactions;

CREATE VIEW CustomerCardDetails AS
    SELECT c.customer_id,c.first_name,c.last_name,cd.card_id,cd.last4,cd.credit_limit,cd.available_limit,
           CASE WHEN c.status='BLOCKED' OR EXISTS (
                SELECT 1 FROM CardBlocks b WHERE b.card_id=cd.card_id AND b.blocked_on<=UTC_TIMESTAMP()
                AND (b.released_at IS NULL OR b.released_at>UTC_TIMESTAMP())) THEN 'BLOCKED'
                WHEN UTC_DATE() NOT BETWEEN cd.issued_date AND cd.expiry_date THEN 'INACTIVE'
                ELSE 'ACTIVE' END AS card_status
    FROM Customers c JOIN Cards cd USING(customer_id);

CREATE VIEW CustomerTransactions AS
    SELECT t.transaction_id,t.transaction_time,t.card_id,cd.last4,c.customer_id,
           c.first_name,c.last_name,m.merchant_id,m.merchant_name,t.city,t.payment_mode,
           t.amount,t.status,t.decline_reason
    FROM Transactions t JOIN Cards cd USING(card_id)
    JOIN Customers c USING(customer_id) JOIN Merchants m USING(merchant_id);

CREATE VIEW HighValueTransactions AS
    SELECT * FROM CustomerTransactions WHERE amount>100000;

CREATE VIEW DailySummary AS
    SELECT card_id,DATE(transaction_time) AS summary_date,COUNT(*) AS total_transactions,
           SUM(status='FAILED') AS failed_count,
           SUM(IF(status='SUCCESS',amount,0)) AS total_amount
    FROM Transactions GROUP BY card_id,DATE(transaction_time);

CREATE VIEW ReviewQueue AS
    SELECT t.*,a.alert_id,a.risk_score,a.severity,COALESCE(r.outcome,'OPEN') AS review_status,
           r.note,r.reviewed_at
    FROM FraudAlerts a JOIN CustomerTransactions t USING(transaction_id)
    LEFT JOIN AlertReviews r USING(alert_id);

CREATE VIEW SignalDetails AS
    SELECT s.transaction_id,s.rule_code,r.label,s.points,s.evidence
    FROM TransactionSignals s JOIN FraudRules r USING(rule_code);

CREATE VIEW MerchantDirectory AS
    SELECT m.merchant_id,m.merchant_name,c.category_name,m.risk_level
    FROM Merchants m JOIN MerchantCategories c USING(category_id);
