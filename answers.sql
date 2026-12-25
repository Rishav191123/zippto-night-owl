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



-- M4: randomisation -> pre-launch orders/user 3.414 vs 3.408, AOV 577.87 vs 575.71
SELECT e.experiment_group,
       COUNT(*) AS users,
       ROUND(AVG(COALESCE(o.orders_before, 0)), 3) AS pre_orders_per_user,
       ROUND(SUM(o.gmv_before) / SUM(o.orders_before), 2) AS pre_aov
FROM experiment_assignment e
LEFT JOIN (SELECT customer_id, COUNT(*) AS orders_before, SUM(gmv) AS gmv_before
           FROM orders_clean
           WHERE created_ist < '2026-09-28'
           GROUP BY customer_id) o ON o.customer_id = e.customer_id
GROUP BY e.experiment_group;

-- M4: city split -> free delivery share 49.5% to 50.5% in all 4 cities
SELECT c.city, e.experiment_group, COUNT(*) AS users
FROM experiment_assignment e
JOIN customers c ON c.customer_id = e.customer_id
GROUP BY c.city, e.experiment_group
ORDER BY c.city, e.experiment_group;

-- M4: conversion (at least 1 night order) -> control 21.18%, free 21.53%
SELECT e.experiment_group,
       COUNT(*) AS users,
       COUNT(o.customer_id) AS converted,
       ROUND(100 * COUNT(o.customer_id) / COUNT(*), 2) AS conversion_pct
FROM experiment_assignment e
LEFT JOIN (SELECT DISTINCT customer_id
           FROM orders_margin
           WHERE is_night) o ON o.customer_id = e.customer_id
GROUP BY e.experiment_group;

-- Fee check: margin before store cost by hour band
-- 12-4 AM 45.87, 6 AM-8 PM 95.61, 8-10 PM 96.07, 10 PM-12 AM 87.68
SELECT
  CASE
    WHEN HOUR(m.created_ist) < 4  THEN '1) 12-4 AM'
    WHEN HOUR(m.created_ist) < 6  THEN '2) 4-6 AM'
    WHEN HOUR(m.created_ist) < 20 THEN '3) 6 AM-8 PM'
    WHEN HOUR(m.created_ist) < 22 THEN '4) 8-10 PM'
    ELSE '5) 10 PM-12 AM'
  END AS hour_band,
  COUNT(*) AS orders_count,
  ROUND(AVG(m.gmv), 2) AS aov,
  ROUND(AVG(m.rider_cost), 2) AS avg_rider_cost,
  ROUND(AVG(m.margin_before_store), 2) AS margin_all,
  ROUND(AVG(CASE WHEN e.experiment_group = 'control'
                 THEN m.margin_before_store END), 2) AS margin_control
FROM orders_margin m
LEFT JOIN experiment_assignment e ON e.customer_id = m.customer_id
GROUP BY hour_band
ORDER BY hour_band;




-- M2: margin per order by city x hour band (store cost only on 12-4 AM)
SELECT m.city,
  CASE
    WHEN HOUR(m.created_ist) < 4  THEN '1) 12-4 AM'
    WHEN HOUR(m.created_ist) < 20 THEN '2) 6 AM-8 PM'
    WHEN HOUR(m.created_ist) < 22 THEN '3) 8-10 PM'
    ELSE '4) 10 PM-12 AM'
  END AS hour_band,
  COUNT(*) AS orders_count,
  ROUND(AVG(m.margin_before_store), 2) AS margin_before_store,
  ROUND((SUM(m.margin_before_store)
         - CASE WHEN MAX(HOUR(m.created_ist)) < 4
                THEN MAX(s.night_stores) * 56 * 2300 ELSE 0 END)
        / COUNT(*), 2) AS margin_after_store
FROM orders_margin m
JOIN (SELECT city, COUNT(*) AS night_stores
      FROM stores WHERE night_enabled = 'True'
      GROUP BY city) s ON s.city = m.city
GROUP BY m.city, hour_band
ORDER BY m.city, hour_band;


-- Bonus: day-order change, night vs other users -> diff -0.053 (95% CI -0.114 to 0.008)
SELECT IF(n.customer_id IS NULL, 'other users', 'night users') AS user_type,
       COUNT(*) AS users,
       AVG(COALESCE(d.chg, 0)) AS avg_change,
       STDDEV_SAMP(COALESCE(d.chg, 0)) / SQRT(COUNT(*)) AS std_error
FROM experiment_assignment e
LEFT JOIN (SELECT DISTINCT customer_id FROM orders_clean
           WHERE is_night AND created_ist >= '2026-09-28') n
       ON n.customer_id = e.customer_id
LEFT JOIN (SELECT customer_id,
                  SUM(IF(created_ist >= '2026-09-28', 1, -1)) AS chg
           FROM orders_clean WHERE NOT is_night
           GROUP BY customer_id) d ON d.customer_id = e.customer_id
GROUP BY user_type;
