-- Disposable, deterministic 100k-row copy of the card history access pattern.
-- mysql -u root -p CreditCardFraudDemo < tools/benchmark.sql
CREATE TEMPORARY TABLE bench_history (
    transaction_id BIGINT PRIMARY KEY, card_id INT NOT NULL,
    transaction_time DATETIME NOT NULL, amount DECIMAL(12,2) NOT NULL,
    status ENUM('SUCCESS','FAILED') NOT NULL,
    INDEX idx_card_history (card_id,transaction_time,transaction_id)
) ENGINE=InnoDB;
INSERT INTO bench_history
WITH RECURSIVE digits(d) AS (SELECT 0 UNION ALL SELECT d+1 FROM digits WHERE d<9),
numbers AS (
    SELECT a.d+10*b.d+100*c.d+1000*d.d+10000*e.d AS n
    FROM digits a CROSS JOIN digits b CROSS JOIN digits c CROSS JOIN digits d CROSS JOIN digits e
)
SELECT n+1,1+MOD(n,100),DATE_ADD('2025-01-01',INTERVAL n MINUTE),50+MOD(n,2500),
       IF(MOD(n,13)=0,'FAILED','SUCCESS') FROM numbers;
SELECT VERSION(),COUNT(*) AS row_count FROM bench_history;
EXPLAIN ANALYZE SELECT COUNT(*),AVG(IF(status='SUCCESS',amount,NULL))
FROM bench_history IGNORE INDEX(idx_card_history)
WHERE card_id=42 AND transaction_time BETWEEN '2025-02-01' AND '2025-03-03';
EXPLAIN ANALYZE SELECT COUNT(*),AVG(IF(status='SUCCESS',amount,NULL))
FROM bench_history
WHERE card_id=42 AND transaction_time BETWEEN '2025-02-01' AND '2025-03-03';
DROP TEMPORARY TABLE bench_history;
