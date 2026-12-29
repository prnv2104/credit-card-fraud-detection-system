USE CreditCardFraudDemo;
INSERT INTO FraudRules(rule_code, label, points) VALUES
  ('HIGH_VALUE', 'High value', 55),
  ('VELOCITY', 'Rapid activity', 35),
  ('DECLINED', 'Payment declined', 10),
  ('FAILURE_BURST', 'Repeated declines', 45),
  ('SPEND_SPIKE', 'Spending spike', 35),
  ('MERCHANT_RISK', 'High-risk merchant', 25);

DELIMITER $$
-- Internal routine invoked once, inside the transaction's AFTER INSERT trigger.
-- History includes the lower time boundary and excludes the current row.
CREATE PROCEDURE EvaluateTransaction(
    IN p_id BIGINT, IN p_card INT, IN p_merchant INT, IN p_time DATETIME,
    IN p_amount DECIMAL(12,2), IN p_failure VARCHAR(32)
)
BEGIN
    DECLARE v_recent, v_failed, v_successes INT DEFAULT 0;
    DECLARE v_average DECIMAL(18,6);
    DECLARE v_merchant_risk VARCHAR(6);

    SELECT COUNT(CASE WHEN transaction_time >= p_time - INTERVAL 5 MINUTE THEN 1 END),
           COUNT(CASE WHEN transaction_time >= p_time - INTERVAL 10 MINUTE AND status='FAILED' THEN 1 END),
           COUNT(CASE WHEN status='SUCCESS' THEN 1 END),
           AVG(CASE WHEN status='SUCCESS' THEN amount END)
      INTO v_recent, v_failed, v_successes, v_average
      FROM Transactions
     WHERE card_id=p_card AND transaction_time BETWEEN p_time - INTERVAL 30 DAY AND p_time
       AND transaction_id <> p_id;
    SELECT risk_level INTO v_merchant_risk FROM Merchants WHERE merchant_id=p_merchant;

    INSERT INTO TransactionSignals(transaction_id, rule_code, points, evidence)
    SELECT p_id, rule_code, points, evidence
      FROM (
        SELECT rule_code, points,
          CASE
            WHEN rule_code='HIGH_VALUE' AND p_amount > 100000
              THEN 'Amount exceeds the INR 1,00,000 threshold.'
            WHEN rule_code='VELOCITY' AND v_recent >= 3
              THEN CONCAT(v_recent + 1, ' attempts on this card in 5 minutes.')
            WHEN rule_code='DECLINED' AND p_failure IS NOT NULL
              THEN CONCAT('Decline reason: ', LOWER(REPLACE(p_failure,'_',' ')), '.')
            WHEN rule_code='FAILURE_BURST' AND p_failure IS NOT NULL AND v_failed >= 2
              THEN CONCAT(v_failed + 1, ' failed attempts on this card in 10 minutes.')
            WHEN rule_code='SPEND_SPIKE' AND v_successes >= 3 AND p_amount >= 5000
                 AND p_amount >= 4 * v_average
              THEN CONCAT('At least 4 times the 30-day average of INR ', ROUND(v_average,2),
                          ' across ', v_successes, ' approved payments.')
            WHEN rule_code='MERCHANT_RISK' AND v_merchant_risk='HIGH'
              THEN 'Merchant is classified as high risk in the demo catalogue.'
          END AS evidence
        FROM FraudRules
      ) AS matches_for_this_payment
     WHERE evidence IS NOT NULL;

    INSERT INTO FraudAlerts(transaction_id, risk_score)
    SELECT p_id, LEAST(100, SUM(points))
    FROM TransactionSignals WHERE transaction_id=p_id HAVING COUNT(*) > 0;
END$$
DELIMITER ;
