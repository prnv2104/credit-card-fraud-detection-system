-- Optional only for a manual installation on a local MySQL demo instance.
-- Use the mysql CLI in batch mode. Stop on an existing account.
CREATE USER 'review_app'@'localhost' IDENTIFIED BY RANDOM PASSWORD;
GRANT SELECT ON CreditCardFraudDemo.CustomerCardDetails TO 'review_app'@'localhost';
GRANT SELECT ON CreditCardFraudDemo.MerchantDirectory TO 'review_app'@'localhost';
GRANT SELECT ON CreditCardFraudDemo.CustomerTransactions TO 'review_app'@'localhost';
GRANT SELECT ON CreditCardFraudDemo.ReviewQueue TO 'review_app'@'localhost';
GRANT SELECT ON CreditCardFraudDemo.SignalDetails TO 'review_app'@'localhost';
GRANT SELECT ON CreditCardFraudDemo.FraudRules TO 'review_app'@'localhost';
GRANT SELECT (transaction_id,card_id,request_id) ON CreditCardFraudDemo.Transactions TO 'review_app'@'localhost';
GRANT EXECUTE ON PROCEDURE CreditCardFraudDemo.ProcessTransaction TO 'review_app'@'localhost';
GRANT EXECUTE ON PROCEDURE CreditCardFraudDemo.ReviewAlert TO 'review_app'@'localhost';
