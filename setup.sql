CREATE DATABASE zippto;
USE zippto;

CREATE TABLE stores (
  store_id VARCHAR(30),
  city VARCHAR(30),
  night_enabled VARCHAR(10)
);

CREATE TABLE riders (
  rider_id VARCHAR(30),
  city VARCHAR(30)
);

SELECT 'stores' AS tbl, COUNT(*) AS row_count FROM stores
UNION ALL
SELECT 'riders', COUNT(*) FROM riders;

SELECT city, night_enabled, COUNT(*) AS n
FROM stores
GROUP BY city, night_enabled
ORDER BY city, night_enabled;

SELECT city, COUNT(*) AS n FROM riders GROUP BY city;

SELECT city, night_enabled, COUNT(*) AS n
FROM stores
GROUP BY city, night_enabled
ORDER BY city, night_enabled;

CREATE TABLE customers (
  customer_id VARCHAR(20) PRIMARY KEY,
  city VARCHAR(30),
  signup_date DATE
);

CREATE TABLE experiment_assignment (
  customer_id VARCHAR(20) PRIMARY KEY,
  experiment_group VARCHAR(20),
  assigned_at DATE
);

USE zippto;
SET GLOBAL local_infile = 1;

LOAD DATA LOCAL INFILE 'C:/Users/user/Downloads/1797833337810-zippto_night_owl_v1.1 (New)/customers.csv'
INTO TABLE customers
FIELDS TERMINATED BY ',' LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'C:/Users/user/Downloads/1797833337810-zippto_night_owl_v1.1 (New)/experiment_assignment.csv'
INTO TABLE experiment_assignment
FIELDS TERMINATED BY ',' LINES TERMINATED BY '\n'
IGNORE 1 LINES;

SELECT 'customers' AS tbl, COUNT(*) AS row_count FROM customers
UNION ALL
SELECT 'experiment_assignment', COUNT(*) FROM experiment_assignment;

CREATE TABLE orders_raw (
  order_id VARCHAR(20), customer_id VARCHAR(20), store_id VARCHAR(10),
  rider_id VARCHAR(10), city VARCHAR(30), created_at VARCHAR(25),
  source_system VARCHAR(20), status VARCHAR(20), gmv DECIMAL(10,2),
  discount DECIMAL(10,2), delivery_fee DECIMAL(10,2), promo_code VARCHAR(20),
  promised_minutes INT, delivered_minutes DECIMAL(5,1), is_test VARCHAR(5)
);

LOAD DATA LOCAL INFILE 'C:/Users/user/Downloads/1797833337810-zippto_night_owl_v1.1 (New)/orders.csv'
INTO TABLE orders_raw
FIELDS TERMINATED BY ',' LINES TERMINATED BY '\n'
IGNORE 1 LINES
(order_id, customer_id, store_id, rider_id, city, created_at, source_system,
 status, gmv, discount, delivery_fee, @promo, promised_minutes, @mins, is_test)
SET promo_code = NULLIF(@promo, ''), delivered_minutes = NULLIF(@mins, '');

SELECT COUNT(*) AS total,
       SUM(promo_code IS NULL) AS no_promo,
       SUM(delivered_minutes IS NULL) AS no_minutes
FROM orders_raw;

CREATE TABLE rider_cost (
  hour INT PRIMARY KEY,
  rider_cost_per_order DECIMAL(6,2)
);

LOAD DATA LOCAL INFILE 'C:/Users/user/Downloads/1797833337810-zippto_night_owl_v1.1 (New)/cost_rider_by_hour.csv'
INTO TABLE rider_cost
FIELDS TERMINATED BY ',' LINES TERMINATED BY '\n'
IGNORE 1 LINES;

SELECT COUNT(*) FROM rider_cost;

SELECT CONCAT('[', city, ']') COLLATE utf8mb4_bin AS city_name,
       COUNT(*) AS n
FROM orders_raw
GROUP BY city_name
ORDER BY n DESC;

SELECT CASE
         WHEN LOWER(TRIM(city)) IN ('bengaluru','bangalore','blr') THEN 'Bengaluru'
         WHEN LOWER(TRIM(city)) IN ('mumbai','bombay') THEN 'Mumbai'
         WHEN LOWER(TRIM(city)) IN ('gurugram','gurgaon') THEN 'Gurugram'
         WHEN LOWER(TRIM(city)) IN ('hyderabad','hyd') THEN 'Hyderabad'
         ELSE 'CHECK'
       END AS clean_city,
       COUNT(*) AS n
FROM orders_raw
GROUP BY clean_city
ORDER BY n DESC;

SELECT source_system,
       SUM(created_at LIKE '%Z') AS utc_rows,
       COUNT(*) AS total
FROM orders_raw
GROUP BY source_system;

SELECT created_at,
       CASE
         WHEN created_at LIKE '%Z'
           THEN STR_TO_DATE(created_at, '%Y-%m-%dT%H:%i:%sZ') + INTERVAL 330 MINUTE
         ELSE STR_TO_DATE(created_at, '%Y-%m-%d %H:%i:%s')
       END AS created_ist
FROM orders_raw
LIMIT 10;

CREATE TABLE orders_step1 AS
SELECT order_id, customer_id, store_id, rider_id,
  CASE
    WHEN LOWER(TRIM(city)) IN ('bengaluru','bangalore','blr') THEN 'Bengaluru'
    WHEN LOWER(TRIM(city)) IN ('mumbai','bombay') THEN 'Mumbai'
    WHEN LOWER(TRIM(city)) IN ('gurugram','gurgaon') THEN 'Gurugram'
    WHEN LOWER(TRIM(city)) IN ('hyderabad','hyd') THEN 'Hyderabad'
  END AS city,
  CASE
    WHEN created_at LIKE '%Z'
      THEN STR_TO_DATE(created_at, '%Y-%m-%dT%H:%i:%sZ') + INTERVAL 330 MINUTE
    ELSE STR_TO_DATE(created_at, '%Y-%m-%d %H:%i:%s')
  END AS created_ist,
  source_system, status, gmv, discount, delivery_fee, promo_code,
  promised_minutes, delivered_minutes, is_test
FROM orders_raw;

SELECT COUNT(*) AS total_rows,
       COUNT(DISTINCT order_id) AS unique_orders,
       COUNT(*) - COUNT(DISTINCT order_id) AS duplicates,
       SUM(created_ist IS NULL) AS null_time,
       SUM(city IS NULL) AS null_city
FROM orders_step1;

CREATE TABLE orders_step2 AS
SELECT *
FROM (
  SELECT s.*,
         ROW_NUMBER() OVER (PARTITION BY order_id
                            ORDER BY source_system) AS rn
  FROM orders_step1 s
) x
WHERE rn = 1
  AND is_test = 'False';
  
  SELECT status, COUNT(*) AS n
FROM orders_step2
GROUP BY status;

CREATE TABLE orders_clean AS
SELECT d.*,
       COALESCE(r.refund_amt, 0) AS refund,
       HOUR(d.created_ist) < 4 AS is_night
FROM orders_step2 d
LEFT JOIN (
  SELECT REPLACE(order_id, '-R', '') AS order_id,
         -SUM(gmv) AS refund_amt
  FROM orders_step2
  WHERE status = 'REFUNDED'
  GROUP BY REPLACE(order_id, '-R', '')
) r ON d.order_id = r.order_id
WHERE d.status = 'DELIVERED';

SELECT COUNT(*) AS delivered,
       SUM(refund > 0) AS refunded_orders,
       SUM(is_night AND created_ist >= '2026-09-28') AS night_since_launch
FROM orders_clean;

USE zippto;

SELECT 'orders_raw rows' AS check_name, COUNT(*) AS your_number, 340249 AS should_be FROM orders_raw
UNION ALL SELECT 'step1 duplicates', COUNT(*) - COUNT(DISTINCT order_id), 3702 FROM orders_step1
UNION ALL SELECT 'step2 rows', COUNT(*), 335647 FROM orders_step2
UNION ALL SELECT 'step2 DELIVERED', COUNT(*), 316981 FROM orders_step2 WHERE status = 'DELIVERED'
UNION ALL SELECT 'step2 REFUNDED', COUNT(*), 10005 FROM orders_step2 WHERE status = 'REFUNDED'
UNION ALL SELECT 'step2 CANCELLED', COUNT(*), 8661 FROM orders_step2 WHERE status = 'CANCELLED'
UNION ALL SELECT 'clean delivered', COUNT(*), 316981 FROM orders_clean
UNION ALL SELECT 'clean refunded orders', SUM(refund > 0), 10005 FROM orders_clean
UNION ALL SELECT 'clean night since launch', SUM(is_night AND created_ist >= '2026-09-28'), 29343 FROM orders_clean
UNION ALL SELECT 'stores rows', COUNT(*), 28 FROM stores
UNION ALL SELECT 'riders rows', COUNT(*), 240 FROM riders;