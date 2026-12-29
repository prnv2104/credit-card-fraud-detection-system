USE CreditCardFraudDemo;
-- The leading card_id also satisfies the FK. Email and request keys are already unique.
CREATE INDEX idx_card_history ON Transactions(card_id, transaction_time, transaction_id);
CREATE INDEX idx_recent ON Transactions(transaction_time, transaction_id);
CREATE INDEX idx_amount ON Transactions(amount);
CREATE INDEX idx_block_window ON CardBlocks(card_id, blocked_on, released_at);
CREATE INDEX idx_triage ON FraudAlerts(risk_score DESC, alert_id DESC);
