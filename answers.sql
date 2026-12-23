-- Zippto Night Owl: answers to the 12 questions (MySQL)
-- Run setup.sql first. It builds orders_clean (delivered orders, IST, deduped, refunds linked).
USE zippto;

-- Q1: delivered orders after cleaning (all 16 weeks)   -> 316,981
SELECT COUNT(*) AS delivered_orders FROM orders_clean;

-- Q2: net GMV (GMV minus refunds) by city since launch, ranked
SELECT city, ROUND(SUM(gmv - refund), 2) AS net_gmv,
       RANK() OVER (ORDER BY SUM(gmv - refund) DESC) AS city_rank
FROM orders_clean
WHERE created_ist >= '2026-09-28'
GROUP BY city
ORDER BY net_gmv DESC;

-- Q3: night share of orders since launch (%)           -> 16.89
SELECT ROUND(100 * SUM(is_night) / COUNT(*), 2) AS night_share_pct,
       SUM(is_night) AS night_orders, COUNT(*) AS all_orders
FROM orders_clean
WHERE created_ist >= '2026-09-28';

-- Q4: average order value (GMV), night vs day          -> night 475.08, day 575.30
SELECT CASE WHEN is_night THEN 'night' ELSE 'day' END AS band,
       COUNT(*) AS orders, ROUND(AVG(gmv), 2) AS aov
FROM orders_clean
WHERE created_ist >= '2026-09-28'
GROUP BY is_night;

-- Q5: on-time % (delivered within promised minutes)    -> night 80.31, day 66.58
SELECT CASE WHEN is_night THEN 'night' ELSE 'day' END AS band,
       COUNT(*) AS orders,
       ROUND(100 * SUM(delivered_minutes <= promised_minutes) / COUNT(*), 2) AS on_time_pct
FROM orders_clean
WHERE created_ist >= '2026-09-28'
GROUP BY is_night;

-- Q6 step 1: per-order margin before the night store cost
-- Assumption: refund is deducted from GMV before the 22% margin is applied.
DROP TABLE IF EXISTS orders_margin;
CREATE TABLE orders_margin AS
SELECT o.*,
       0.22 * (o.gmv - o.refund - o.discount) + o.delivery_fee AS revenue,
       r.rider_cost_per_order AS rider_cost,
       0.22 * (o.gmv - o.refund - o.discount) + o.delivery_fee
         - r.rider_cost_per_order - 7 AS margin_before_store
FROM orders_clean o
JOIN rider_cost r ON r.hour = HOUR(o.created_ist)
WHERE o.created_ist >= '2026-09-28';

-- Q6 step 2: night store cost = 16 night stores x 56 nights x Rs 2300, incl. nights with no orders
-- Q6 step 3: margin per order. Day has no store cost.  -> day +94.88, night -24.36
SELECT 'day' AS band, COUNT(*) AS orders,
       ROUND(AVG(margin_before_store), 2) AS margin_per_order
FROM orders_margin WHERE NOT is_night
UNION ALL
SELECT 'night', COUNT(*),
       ROUND((SUM(margin_before_store)
              - (SELECT COUNT(*) FROM stores WHERE night_enabled = 'True')
                * (SELECT COUNT(DISTINCT DATE(created_ist)) FROM orders_margin WHERE is_night)
                * 2300) / COUNT(*), 2)
FROM orders_margin WHERE is_night;

-- Q7: night margin per order by city (worst first)     -> Hyderabad -54.67
SELECT m.city, COUNT(*) AS night_orders,
       ROUND(SUM(m.margin_before_store), 0) AS margin_before_store,
       s.night_stores * 56 * 2300 AS store_cost,
       ROUND((SUM(m.margin_before_store) - s.night_stores * 56 * 2300) / COUNT(*), 2) AS night_margin_per_order
FROM orders_margin m
JOIN (SELECT city, COUNT(*) AS night_stores
      FROM stores WHERE night_enabled = 'True' GROUP BY city) s ON s.city = m.city
WHERE m.is_night
GROUP BY m.city, s.night_stores
ORDER BY night_margin_per_order;

-- Q8: night repeat rate (2+ night orders among night customers)  -> 85.72
SELECT COUNT(*) AS night_customers, SUM(orders >= 2) AS repeat_customers,
       ROUND(100 * SUM(orders >= 2) / COUNT(*), 2) AS night_repeat_pct
FROM (SELECT customer_id, COUNT(*) AS orders
      FROM orders_clean
      WHERE is_night AND created_ist >= '2026-09-28'
      GROUP BY customer_id) t;

-- Q9: refund rate (refunded GMV / GMV), night vs day   -> night 2.72, day 1.81
SELECT CASE WHEN is_night THEN 'night' ELSE 'day' END AS band,
       ROUND(SUM(refund), 0) AS refunded_gmv, ROUND(SUM(gmv), 0) AS gmv,
       ROUND(100 * SUM(refund) / SUM(gmv), 2) AS refund_rate_pct
FROM orders_clean
WHERE created_ist >= '2026-09-28'
GROUP BY is_night;

-- Q10: duplicate order rows removed                    -> 3,702 (1,133 exact + 2,569 across systems)
SELECT COUNT(*) - COUNT(DISTINCT order_id) AS duplicates_removed FROM orders_step1;

-- Q11: raw rows stamped in UTC                         -> 102,224
SELECT SUM(created_at LIKE '%Z') AS utc_rows FROM orders_raw;

-- Q12: night orders per assigned user -> control 0.6501, free 0.7467 (lift 14.85%)
SELECT e.experiment_group,
       COUNT(*) AS users,
       SUM(COALESCE(o.night_orders, 0)) AS night_orders,
       ROUND(SUM(COALESCE(o.night_orders, 0)) / COUNT(*), 4) AS night_orders_per_user
FROM experiment_assignment e
LEFT JOIN (SELECT customer_id, COUNT(*) AS night_orders
           FROM orders_margin
           WHERE is_night
           GROUP BY customer_id) o ON o.customer_id = e.customer_id
GROUP BY e.experiment_group;


-- M4: night margin by experiment group (before store cost) -> control 59.13, free 34.43
SELECT e.experiment_group,
       COUNT(*) AS night_orders,
       ROUND(AVG(m.gmv), 2) AS aov,
       ROUND(AVG(m.delivery_fee), 2) AS avg_fee,
       ROUND(AVG(m.margin_before_store), 2) AS margin_per_order,
       ROUND(SUM(m.margin_before_store), 0) AS total_margin
FROM orders_margin m
JOIN experiment_assignment e ON e.customer_id = m.customer_id
WHERE m.is_night
GROUP BY e.experiment_group;

-- M4: weekly lift (novelty effect) -> week 1 36.57%, week 8 -0.03%
SELECT FLOOR(DATEDIFF(DATE(m.created_ist), '2026-09-28') / 7) + 1 AS week_no,
       COUNT(DISTINCT DATE(m.created_ist)) AS days,
       ROUND(SUM(e.experiment_group = 'control') / MAX(n.control_users), 4) AS control_per_user,
       ROUND(SUM(e.experiment_group = 'free_delivery') / MAX(n.free_users), 4) AS free_per_user,
       ROUND(100 * ((SUM(e.experiment_group = 'free_delivery') / MAX(n.free_users))
           / (SUM(e.experiment_group = 'control') / MAX(n.control_users)) - 1), 2) AS lift_pct
FROM orders_margin m
JOIN experiment_assignment e ON e.customer_id = m.customer_id
CROSS JOIN (SELECT SUM(experiment_group = 'control') AS control_users,
                   SUM(experiment_group = 'free_delivery') AS free_users
            FROM experiment_assignment) n
WHERE m.is_night
GROUP BY week_no
ORDER BY week_no;
