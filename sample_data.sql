-- Synthetic data. The seed goes through the same path as the simulator.
USE CreditCardFraudDemo;
INSERT INTO MerchantCategories(category_name) VALUES
 ('Grocery'),('Electronics'),('Restaurant'),('Fuel'),('Healthcare'),('Travel'),
 ('Fashion'),('Entertainment'),('Education'),('Online shopping');
INSERT INTO Customers(first_name,last_name,email,city) VALUES
 ('Rahul','Sharma','rahul@example.test','Delhi'),
 ('Priya','Verma','priya@example.test','Mumbai'),
 ('Aman','Singh','aman@example.test','Chandigarh'),
 ('Sneha','Gupta','sneha@example.test','Bengaluru'),
 ('Rohit','Mehta','rohit@example.test','Pune'),
 ('Anjali','Kapoor','anjali@example.test','Jaipur'),
 ('Vikas','Arora','vikas@example.test','Lucknow'),
 ('Neha','Joshi','neha@example.test','Indore'),
 ('Karan','Malhotra','karan@example.test','Hyderabad'),
 ('Simran','Kaur','simran@example.test','Amritsar');
INSERT INTO Merchants(merchant_name,category_id,city,risk_level) VALUES
 ('Cartlane',10,'Bengaluru','LOW'),('Pixel Depot',2,'Bengaluru','MEDIUM'),
 ('Green Basket',1,'Delhi','LOW'),('Daily Pantry',1,'Mumbai','LOW'),
 ('Roast House',3,'Delhi','LOW'),('Field Trips',6,'Chandigarh','MEDIUM'),
 ('Metro Fuel',4,'Delhi','LOW'),('Nova Tickets',8,'Jaipur','HIGH'),
 ('Care Pharmacy',5,'Delhi','LOW'),('Jetline Travel',6,'Gurugram','MEDIUM');
INSERT INTO Cards(card_id,customer_id,last4,credit_limit,available_limit,issued_date,expiry_date)
SELECT customer_id,customer_id,LPAD(MOD(2507*customer_id+1921,10000),4,'0'),
       200000+customer_id*10000,200000+customer_id*10000,'2020-01-01','2099-12-31'
FROM Customers ORDER BY customer_id;
INSERT INTO Cards(card_id,customer_id,last4,credit_limit,available_limit,issued_date,expiry_date)
VALUES (11,1,'8136',25000,25000,'2020-01-01','2099-12-31');
INSERT INTO CardBlocks(card_id,reason,blocked_on) VALUES(11,'Demo block','2020-02-01');

DELIMITER $$
CREATE PROCEDURE SeedWeek()
BEGIN
    DECLARE d, n, c INT DEFAULT 0;
    DECLARE day_start DATETIME;
    DECLARE home_city VARCHAR(50);
    DECLARE a BIGINT;
    SET d=0;
    WHILE d<7 DO
        SET day_start=UTC_DATE() - INTERVAL (7-d) DAY;
        SET n=0;
        WHILE n<ELT(d+1,18,25,21,32,23,35,28) DO
            SET c=1+MOD(n+3*d,10);
            SELECT city INTO home_city FROM Customers WHERE customer_id=c;
            CALL ProcessTransaction(c,CONCAT('day-',d,'-',n),ELT(1+MOD(3*n+d,9),1,2,3,4,5,6,7,9,10),
                175+MOD(n*463+d*629,2600),day_start+INTERVAL (360+n*18) MINUTE,
                home_city,ELT(1+MOD(n+d,4),'CHIP','ONLINE','SWIPE','CONTACTLESS'),FALSE);
            SET n=n+1;
        END WHILE;
        CALL ProcessTransaction(d+1,CONCAT('decline-',d),3,780,day_start+INTERVAL 17 HOUR,'Delhi','CHIP',TRUE);
        IF d IN (0,2,3,6) THEN
            CALL ProcessTransaction(d+2,CONCAT('risk-',d),8,2100,day_start+INTERVAL 18 HOUR,'Jaipur','ONLINE',FALSE);
        END IF;
        IF d IN (1,3,5) THEN
            CALL ProcessTransaction(d+2,CONCAT('spike-',d),6,18500+d*700,day_start+INTERVAL 19 HOUR,'Mumbai','ONLINE',FALSE);
        END IF;
        SET d=d+1;
    END WHILE;
    CALL ProcessTransaction(2,'burst-1',1,499,day_start+INTERVAL 1200 MINUTE,'Mumbai','ONLINE',TRUE);
    CALL ProcessTransaction(2,'burst-2',1,499,day_start+INTERVAL 1201 MINUTE,'Mumbai','ONLINE',TRUE);
    CALL ProcessTransaction(2,'burst-3',1,499,day_start+INTERVAL 1202 MINUTE,'Mumbai','ONLINE',TRUE);
    CALL ProcessTransaction(2,'burst-4',1,499,day_start+INTERVAL 1203 MINUTE,'Mumbai','ONLINE',FALSE);
    CALL ProcessTransaction(4,'over-limit',2,295000,day_start+INTERVAL 1240 MINUTE,'Delhi','ONLINE',FALSE);
    CALL ProcessTransaction(9,'large',10,125000,day_start+INTERVAL 1275 MINUTE,'Hyderabad','ONLINE',FALSE);
    CALL ProcessTransaction(6,'multi',8,112400,day_start+INTERVAL 1310 MINUTE,'Jaipur','ONLINE',FALSE);

    SELECT MIN(alert_id) INTO a FROM FraudAlerts;
    CALL ReviewAlert(a,'CLEARED','Customer confirmed a failed attempt in the demo.');
    SELECT alert_id INTO a FROM ReviewQueue WHERE card_id=2 AND merchant_id=8 ORDER BY alert_id LIMIT 1;
    CALL ReviewAlert(a,'FRAUD','Customer reported an unrecognised booking in the demo.');
END$$
DELIMITER ;
CALL SeedWeek();
DROP PROCEDURE SeedWeek;
