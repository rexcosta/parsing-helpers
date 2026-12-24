-- ANSI SQL: Complex SELECT with CTEs, JOINs, subquery, GROUP BY, HAVING, ORDER BY, UNION
WITH regional_sales AS (
    SELECT region, SUM(amount) AS total_sales
    FROM orders
    GROUP BY region
    HAVING SUM(amount) > 1000
),
top_regions AS (
    SELECT region
    FROM regional_sales
    WHERE total_sales > (SELECT SUM(total_sales) / 10 FROM regional_sales)
)
SELECT
    o.region,
    o.product,
    SUM(o.quantity) AS total_qty,
    AVG(o.amount) AS avg_amount,
    COUNT(DISTINCT o.customer_id) AS unique_customers
FROM orders o
INNER JOIN customers c ON o.customer_id = c.id
LEFT OUTER JOIN products p ON o.product = p.name
WHERE o.region IN (SELECT region FROM top_regions)
  AND o.order_date BETWEEN '2024-01-01' AND '2024-12-31'
  AND o.status IS NOT NULL
GROUP BY o.region, o.product
HAVING SUM(o.quantity) > 10
ORDER BY total_qty DESC, o.region ASC

UNION ALL

SELECT
    'OTHER' AS region,
    'MISC' AS product,
    0 AS total_qty,
    0 AS avg_amount,
    0 AS unique_customers
FROM DUAL;
