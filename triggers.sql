USE CreditCardFraudDemo;
DELIMITER $$
-- Serialize authorizations per card and derive the result server-side.
CREATE TRIGGER AuthorizePayment BEFORE INSERT ON Transactions
FOR EACH ROW
BEGIN
    DECLARE v_available DECIMAL(12,2);
    DECLARE v_start, v_end DATE;
    DECLARE v_customer INT;
    DECLARE v_state VARCHAR(7);
    SELECT available_limit, issued_date, expiry_date, customer_id
      INTO v_available, v_start, v_end, v_customer
      FROM Cards WHERE card_id=NEW.card_id FOR UPDATE;
    IF v_available IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Unknown card';
    END IF;
    SELECT status INTO v_state FROM Customers WHERE customer_id=v_customer FOR SHARE;
    IF EXISTS (SELECT 1 FROM Transactions
               WHERE card_id=NEW.card_id AND transaction_time>NEW.transaction_time) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Out-of-order card event';
    END IF;
    SET NEW.decline_reason = CASE
      WHEN v_state='BLOCKED' THEN 'CUSTOMER_BLOCKED'
      WHEN DATE(NEW.transaction_time) NOT BETWEEN v_start AND v_end THEN 'OUTSIDE_VALIDITY'
      WHEN EXISTS (SELECT 1 FROM CardBlocks WHERE card_id=NEW.card_id
                   AND blocked_on<=NEW.transaction_time
                   AND (released_at IS NULL OR released_at>NEW.transaction_time)) THEN 'CARD_BLOCKED'
      WHEN NEW.amount>v_available THEN 'INSUFFICIENT_LIMIT'
      WHEN NEW.simulate_failure THEN 'SIMULATED_FAILURE'
      ELSE NULL END;
    SET NEW.status=IF(NEW.decline_reason IS NULL,'SUCCESS','FAILED');
END$$

CREATE TRIGGER UpdateAvailableLimit AFTER INSERT ON Transactions
FOR EACH ROW
BEGIN
    IF NEW.status='SUCCESS' THEN
        UPDATE Cards SET available_limit=available_limit-NEW.amount WHERE card_id=NEW.card_id;
    END IF;
END$$

CREATE TRIGGER LogTransaction AFTER INSERT ON Transactions
FOR EACH ROW
    INSERT INTO TransactionLogs(transaction_id, action) VALUES(NEW.transaction_id,NEW.status)$$

CREATE TRIGGER AutoFraudAlert AFTER INSERT ON Transactions
FOR EACH ROW
    CALL EvaluateTransaction(NEW.transaction_id,NEW.card_id,NEW.merchant_id,
                             NEW.transaction_time,NEW.amount,NEW.decline_reason)$$
DELIMITER ;
