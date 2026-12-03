-- =====================================================================
-- Customer Repeat Purchase & Retention Analysis
-- Dataset : UCI Online Retail II, sheet "Year 2010-2011"
-- Database: PostgreSQL (database: retail_retention)
-- Run the sections in order.
-- =====================================================================


-- =====================================================================
-- 1. STAGING TABLE
-- StockCode and Invoice stay TEXT because they mix numbers and letters.
-- Import Retail_Clean_for_SQL.csv into this table after creating it.
-- =====================================================================
CREATE TABLE stg_retail (
    invoice      TEXT,
    stockcode    TEXT,
    description  TEXT,
    quantity     INTEGER,
    invoicedate  TIMESTAMP,
    price        NUMERIC(10,2),
    customer_id  INTEGER,
    country      TEXT
);


-- =====================================================================
-- 2. DATA CHECKS
-- =====================================================================

-- Check the file import
SELECT COUNT(*)                    AS total_rows,
       COUNT(DISTINCT customer_id) AS total_customers,
       MIN(invoicedate)            AS first_date,
       MAX(invoicedate)            AS last_date
FROM stg_retail;

-- Missing customer ids
SELECT COUNT(*) AS missing_customer_ids
FROM stg_retail
WHERE customer_id IS NULL;

-- Cancelled lines (invoice starts with 'C')
SELECT COUNT(*) AS cancelled_lines
FROM stg_retail
WHERE invoice LIKE 'C%';

-- Customers with more than one country
SELECT customer_id, COUNT(DISTINCT country) AS country_count
FROM stg_retail
GROUP BY customer_id
HAVING COUNT(DISTINCT country) > 1;

-- Look at the customer found above (12431)
SELECT country,
       COUNT(*)         AS rows_count,
       MIN(invoicedate) AS first_date,
       MAX(invoicedate) AS last_date
FROM stg_retail
WHERE customer_id = 12431
GROUP BY country;


-- =====================================================================
-- 3. CUSTOMERS TABLE
-- One row per customer. If a customer has two countries,
-- keep the most recent one.
-- =====================================================================
CREATE TABLE customers AS
SELECT DISTINCT ON (customer_id)
       customer_id,
       country,
       CASE WHEN country = 'United Kingdom' THEN 'UK' ELSE 'Non-UK' END AS region_group
FROM stg_retail
ORDER BY customer_id, invoicedate DESC;

ALTER TABLE customers ADD PRIMARY KEY (customer_id);


-- =====================================================================
-- 4. TRANSACTIONS TABLE
-- One row per order line. Cancelled invoices are flagged, not deleted.
-- =====================================================================
CREATE TABLE transactions AS
SELECT ROW_NUMBER() OVER () AS line_id,
       invoice,
       stockcode,
       description,
       quantity,
       invoicedate,
       price,
       ROUND(quantity * price, 2) AS revenue,
       (LEFT(invoice, 1) = 'C')   AS is_cancelled,
       customer_id
FROM stg_retail;

ALTER TABLE transactions ADD PRIMARY KEY (line_id);
ALTER TABLE transactions
    ADD FOREIGN KEY (customer_id) REFERENCES customers (customer_id);


-- =====================================================================
-- 5. CHECK THE TABLES
-- =====================================================================
SELECT 'customers' AS tbl, COUNT(*) FROM customers
UNION ALL
SELECT 'transactions', COUNT(*) FROM transactions;

-- Top 10 customers by revenue (cancelled invoices excluded)
SELECT c.customer_id,
       c.country,
       COUNT(DISTINCT t.invoice) AS total_orders,
       ROUND(SUM(t.revenue), 2)  AS total_revenue
FROM customers c
JOIN transactions t ON t.customer_id = c.customer_id
WHERE t.is_cancelled = FALSE
GROUP BY c.customer_id, c.country
ORDER BY total_revenue DESC
LIMIT 10;


-- =====================================================================
-- 6. ONE-TIME VS REPEAT CUSTOMERS
-- Repeat   = 2 or more distinct non-cancelled invoices
-- One-time = exactly 1
-- =====================================================================
WITH cust_orders AS (
    SELECT customer_id,
           COUNT(DISTINCT invoice) AS order_count
    FROM transactions
    WHERE is_cancelled = FALSE
    GROUP BY customer_id
)
SELECT CASE WHEN order_count = 1 THEN 'One-time' ELSE 'Repeat' END AS customer_type,
       COUNT(*) AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_customers
FROM cust_orders
GROUP BY 1;


-- =====================================================================
-- 7. CUSTOMERS BY COUNTRY
-- =====================================================================
SELECT country, COUNT(*) AS customers
FROM customers
GROUP BY country
ORDER BY customers DESC;


-- =====================================================================
-- 8. MONTHLY CUSTOMER TABLE
-- One row for each customer and each month they bought something.
-- =====================================================================
CREATE TABLE monthly_customers AS
SELECT DISTINCT customer_id,
       DATE_TRUNC('month', invoicedate)::date AS m
FROM transactions
WHERE is_cancelled = FALSE;


-- =====================================================================
-- 9. MONTHLY RETENTION
-- Of the customers who bought in month M, what share bought again in M+1?
-- LEFT JOIN keeps customers who did not return, so they still count in
-- the denominator.
-- Dec 2011 is a partial month, so ignore the Nov to Dec result when you
-- average the retention.
-- =====================================================================
SELECT a.m                    AS month,
       COUNT(a.customer_id)   AS customers,
       COUNT(b.customer_id)   AS came_back_next_month,
       ROUND(100.0 * COUNT(b.customer_id) / COUNT(a.customer_id), 1) AS retention_pct
FROM monthly_customers a
LEFT JOIN monthly_customers b
       ON b.customer_id = a.customer_id
      AND b.m = a.m + INTERVAL '1 month'
WHERE a.m < DATE '2011-12-01'
GROUP BY a.m
ORDER BY a.m;
