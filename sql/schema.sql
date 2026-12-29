-- Fresh demo database. No DROP and no writes to the original CreditCardFraudDB.
CREATE DATABASE IF NOT EXISTS CreditCardFraudDemo
  CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE CreditCardFraudDemo;

CREATE TABLE Customers (
    customer_id INT PRIMARY KEY AUTO_INCREMENT,
    first_name VARCHAR(50) NOT NULL,
    last_name VARCHAR(50) NOT NULL,
    email VARCHAR(100) NOT NULL UNIQUE,
    city VARCHAR(50) NOT NULL,
    status ENUM('ACTIVE','BLOCKED') NOT NULL DEFAULT 'ACTIVE'
) ENGINE=InnoDB;

CREATE TABLE MerchantCategories (
    category_id INT PRIMARY KEY AUTO_INCREMENT,
    category_name VARCHAR(50) NOT NULL UNIQUE
) ENGINE=InnoDB;

CREATE TABLE Merchants (
    merchant_id INT PRIMARY KEY AUTO_INCREMENT,
    merchant_name VARCHAR(100) NOT NULL,
    category_id INT NOT NULL,
    city VARCHAR(50) NOT NULL,
    risk_level ENUM('LOW','MEDIUM','HIGH') NOT NULL DEFAULT 'LOW',
    FOREIGN KEY (category_id) REFERENCES MerchantCategories(category_id)
) ENGINE=InnoDB;

-- No payment credentials. card_id is an internal identifier, last4 is display-only.
CREATE TABLE Cards (
    card_id INT PRIMARY KEY AUTO_INCREMENT,
    customer_id INT NOT NULL,
    last4 CHAR(4) CHARACTER SET ascii NOT NULL,
    issued_date DATE NOT NULL,
    expiry_date DATE NOT NULL,
    credit_limit DECIMAL(12,2) NOT NULL,
    available_limit DECIMAL(12,2) NOT NULL,
    CHECK (last4 REGEXP '^[0-9]{4}$'),
    CHECK (issued_date <= expiry_date),
    CHECK (credit_limit > 0 AND available_limit BETWEEN 0 AND credit_limit),
    FOREIGN KEY (customer_id) REFERENCES Customers(customer_id)
) ENGINE=InnoDB;

CREATE TABLE CardBlocks (
    block_id INT PRIMARY KEY AUTO_INCREMENT,
    card_id INT NOT NULL,
    reason VARCHAR(160) NOT NULL,
    blocked_on DATETIME NOT NULL,
    released_at DATETIME,
    CHECK (released_at IS NULL OR released_at > blocked_on),
    FOREIGN KEY (card_id) REFERENCES Cards(card_id)
) ENGINE=InnoDB;

CREATE TABLE Transactions (
    transaction_id BIGINT PRIMARY KEY AUTO_INCREMENT,
    card_id INT NOT NULL,
    request_id VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    merchant_id INT NOT NULL,
    amount DECIMAL(12,2) NOT NULL,
    transaction_time DATETIME NOT NULL,
    city VARCHAR(50) NOT NULL,
    payment_mode ENUM('SWIPE','ONLINE','CONTACTLESS','CHIP') NOT NULL,
    simulate_failure BOOLEAN NOT NULL DEFAULT FALSE,
    status ENUM('SUCCESS','FAILED') NOT NULL DEFAULT 'SUCCESS',
    decline_reason ENUM('CUSTOMER_BLOCKED','CARD_BLOCKED','OUTSIDE_VALIDITY',
                        'INSUFFICIENT_LIMIT','SIMULATED_FAILURE'),
    UNIQUE KEY uq_request (card_id, request_id),
    CHECK (amount > 0 AND CHAR_LENGTH(TRIM(city)) > 0),
    CHECK (CHAR_LENGTH(TRIM(request_id)) > 0 AND simulate_failure IN (0,1)),
    CHECK ((status = 'SUCCESS') = (decline_reason IS NULL)),
    FOREIGN KEY (card_id) REFERENCES Cards(card_id),
    FOREIGN KEY (merchant_id) REFERENCES Merchants(merchant_id)
) ENGINE=InnoDB;

CREATE TABLE FraudRules (
    rule_code VARCHAR(32) PRIMARY KEY,
    label VARCHAR(80) NOT NULL,
    points TINYINT UNSIGNED NOT NULL,
    CHECK (points BETWEEN 1 AND 100)
) ENGINE=InnoDB;

-- Store the evidence and points used at decision time, even if weights change later.
CREATE TABLE TransactionSignals (
    transaction_id BIGINT NOT NULL,
    rule_code VARCHAR(32) NOT NULL,
    points TINYINT UNSIGNED NOT NULL,
    evidence VARCHAR(220) NOT NULL,
    PRIMARY KEY (transaction_id, rule_code),
    FOREIGN KEY (transaction_id) REFERENCES Transactions(transaction_id),
    FOREIGN KEY (rule_code) REFERENCES FraudRules(rule_code)
) ENGINE=InnoDB;

CREATE TABLE FraudAlerts (
    alert_id BIGINT PRIMARY KEY AUTO_INCREMENT,
    transaction_id BIGINT NOT NULL UNIQUE,
    risk_score TINYINT UNSIGNED NOT NULL,
    severity VARCHAR(6) GENERATED ALWAYS AS
      (CASE WHEN risk_score >= 50 THEN 'HIGH'
            WHEN risk_score >= 30 THEN 'MEDIUM' ELSE 'LOW' END) STORED,
    created_at DATETIME NOT NULL DEFAULT (UTC_TIMESTAMP()),
    CHECK (risk_score BETWEEN 1 AND 100),
    FOREIGN KEY (transaction_id) REFERENCES Transactions(transaction_id)
) ENGINE=InnoDB;

-- One final decision per alert. Absence of a review means OPEN.
CREATE TABLE AlertReviews (
    alert_id BIGINT PRIMARY KEY,
    outcome ENUM('FRAUD','CLEARED') NOT NULL,
    note VARCHAR(240) NOT NULL,
    reviewed_at DATETIME NOT NULL DEFAULT (UTC_TIMESTAMP()),
    CHECK (CHAR_LENGTH(TRIM(note)) BETWEEN 3 AND 240),
    FOREIGN KEY (alert_id) REFERENCES FraudAlerts(alert_id)
) ENGINE=InnoDB;

CREATE TABLE TransactionLogs (
    log_id BIGINT PRIMARY KEY AUTO_INCREMENT,
    transaction_id BIGINT NOT NULL UNIQUE,
    action ENUM('SUCCESS','FAILED') NOT NULL,
    action_time DATETIME NOT NULL DEFAULT (UTC_TIMESTAMP()),
    FOREIGN KEY (transaction_id) REFERENCES Transactions(transaction_id)
) ENGINE=InnoDB;
