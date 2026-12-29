-- The Compose entrypoint creates this demo account. Limit it after initialization.
REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'review_app'@'%';
GRANT SELECT ON CreditCardFraudDemo.CustomerCardDetails TO 'review_app'@'%';
GRANT SELECT ON CreditCardFraudDemo.MerchantDirectory TO 'review_app'@'%';
GRANT SELECT ON CreditCardFraudDemo.CustomerTransactions TO 'review_app'@'%';
GRANT SELECT ON CreditCardFraudDemo.ReviewQueue TO 'review_app'@'%';
GRANT SELECT ON CreditCardFraudDemo.SignalDetails TO 'review_app'@'%';
GRANT SELECT ON CreditCardFraudDemo.FraudRules TO 'review_app'@'%';
GRANT SELECT (transaction_id,card_id,request_id) ON CreditCardFraudDemo.Transactions TO 'review_app'@'%';
GRANT EXECUTE ON PROCEDURE CreditCardFraudDemo.ProcessTransaction TO 'review_app'@'%';
GRANT EXECUTE ON PROCEDURE CreditCardFraudDemo.ReviewAlert TO 'review_app'@'%';
