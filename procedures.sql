USE CreditCardFraudDemo;
DELIMITER $$
-- Public write path. Run as a standalone CALL, outside another transaction.
-- NULL time means server UTC. The API never allows client-supplied timestamps.
CREATE PROCEDURE ProcessTransaction(
    IN p_card INT, IN p_key VARCHAR(64), IN p_merchant INT, IN p_amount DECIMAL(12,2),
    IN p_time DATETIME, IN p_city VARCHAR(50), IN p_mode VARCHAR(16), IN p_fail BOOLEAN
)
BEGIN
    DECLARE v_card INT;
    DECLARE v_id BIGINT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    IF p_amount IS NULL OR p_amount<=0 OR p_key IS NULL OR TRIM(p_key)=''
       OR p_city IS NULL OR TRIM(p_city)='' OR p_mode IS NULL
       OR p_mode NOT IN ('ONLINE','CHIP','SWIPE','CONTACTLESS')
       OR p_fail IS NULL OR p_fail NOT IN (0,1) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Invalid payment input';
    END IF;
    -- Acquire the card lock before the first consistent read, including on retries.
    SELECT card_id INTO v_card FROM Cards WHERE card_id=p_card FOR UPDATE;
    IF v_card IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Unknown card';
    END IF;
    SELECT MAX(transaction_id) INTO v_id FROM Transactions
        WHERE card_id=p_card AND request_id=p_key;
    IF v_id IS NOT NULL THEN
        IF NOT EXISTS (SELECT 1 FROM Transactions WHERE transaction_id=v_id
            AND merchant_id=p_merchant AND amount=p_amount AND CAST(city AS BINARY)=CAST(TRIM(p_city) AS BINARY)
            AND payment_mode=p_mode AND simulate_failure=p_fail
            AND (p_time IS NULL OR transaction_time=p_time)) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Request key reused with different data';
        END IF;
    ELSE
        IF NOT EXISTS (SELECT 1 FROM Merchants WHERE merchant_id=p_merchant) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Unknown merchant';
        END IF;
        INSERT INTO Transactions(card_id,request_id,merchant_id,amount,transaction_time,city,payment_mode,simulate_failure)
        VALUES(p_card,p_key,p_merchant,p_amount,COALESCE(p_time,UTC_TIMESTAMP()),TRIM(p_city),p_mode,p_fail);
    END IF;
    COMMIT;
END$$

CREATE PROCEDURE ReviewAlert(IN p_alert BIGINT, IN p_outcome VARCHAR(12), IN p_note VARCHAR(240))
BEGIN
    DECLARE v_alert BIGINT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    IF p_outcome IS NULL OR p_outcome NOT IN ('FRAUD','CLEARED')
       OR p_note IS NULL OR CHAR_LENGTH(TRIM(p_note))<3 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='A decision and review note are required';
    END IF;
    SELECT alert_id INTO v_alert FROM FraudAlerts WHERE alert_id=p_alert FOR UPDATE;
    IF v_alert IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Unknown alert';
    END IF;
    IF EXISTS (SELECT 1 FROM AlertReviews WHERE alert_id=p_alert) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Alert already reviewed';
    END IF;
    INSERT INTO AlertReviews(alert_id,outcome,note) VALUES(p_alert,p_outcome,TRIM(p_note));
    COMMIT;
END$$

CREATE PROCEDURE GetCustomerTransactions(IN custID INT)
    SELECT * FROM CustomerTransactions WHERE customer_id=custID
    ORDER BY transaction_time DESC,transaction_id DESC$$

CREATE PROCEDURE CustomerTotalSpending(IN custID INT)
    SELECT c.customer_id,c.first_name,c.last_name,COALESCE(SUM(t.amount),0) AS TotalSpent
    FROM Customers c LEFT JOIN Cards cd USING(customer_id)
    LEFT JOIN SuccessfulTransactions t USING(card_id)
    WHERE c.customer_id=custID GROUP BY c.customer_id,c.first_name,c.last_name$$

CREATE PROCEDURE HighValueTransactionsReport(IN limitAmount DECIMAL(12,2))
    SELECT * FROM CustomerTransactions WHERE amount>limitAmount
    ORDER BY amount DESC,transaction_id DESC$$
DELIMITER ;
