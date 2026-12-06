USE olist_db;

-- 1. Perbandingan jumlah baris (staging vs 3NF beserta selisih)
SELECT 'geolocation' AS tabel,
       (SELECT COUNT(*) FROM stg_geolocation) AS baris_staging,
       (SELECT COUNT(*) FROM geolocation) AS baris_final,
       CAST((SELECT COUNT(*) FROM geolocation) AS SIGNED) - CAST((SELECT COUNT(*) FROM stg_geolocation) AS SIGNED) AS selisih
UNION ALL
SELECT 'product_categories',
       (SELECT COUNT(*) FROM stg_product_categories),
       (SELECT COUNT(*) FROM product_categories),
       CAST((SELECT COUNT(*) FROM product_categories) AS SIGNED) - CAST((SELECT COUNT(*) FROM stg_product_categories) AS SIGNED)
UNION ALL
SELECT 'customers',
       (SELECT COUNT(*) FROM stg_customers),
       (SELECT COUNT(*) FROM customers),
       CAST((SELECT COUNT(*) FROM customers) AS SIGNED) - CAST((SELECT COUNT(*) FROM stg_customers) AS SIGNED)
UNION ALL
SELECT 'sellers',
       (SELECT COUNT(*) FROM stg_sellers),
       (SELECT COUNT(*) FROM sellers),
       CAST((SELECT COUNT(*) FROM sellers) AS SIGNED) - CAST((SELECT COUNT(*) FROM stg_sellers) AS SIGNED)
UNION ALL
SELECT 'products',
       (SELECT COUNT(*) FROM stg_products),
       (SELECT COUNT(*) FROM products),
       CAST((SELECT COUNT(*) FROM products) AS SIGNED) - CAST((SELECT COUNT(*) FROM stg_products) AS SIGNED)
UNION ALL
SELECT 'orders',
       (SELECT COUNT(*) FROM stg_orders),
       (SELECT COUNT(*) FROM orders),
       CAST((SELECT COUNT(*) FROM orders) AS SIGNED) - CAST((SELECT COUNT(*) FROM stg_orders) AS SIGNED)
UNION ALL
SELECT 'order_items',
       (SELECT COUNT(*) FROM stg_order_items),
       (SELECT COUNT(*) FROM order_items),
       CAST((SELECT COUNT(*) FROM order_items) AS SIGNED) - CAST((SELECT COUNT(*) FROM stg_order_items) AS SIGNED)
UNION ALL
SELECT 'order_payments',
       (SELECT COUNT(*) FROM stg_order_payments),
       (SELECT COUNT(*) FROM order_payments),
       CAST((SELECT COUNT(*) FROM order_payments) AS SIGNED) - CAST((SELECT COUNT(*) FROM stg_order_payments) AS SIGNED)
UNION ALL
SELECT 'order_reviews',
       (SELECT COUNT(*) FROM stg_order_reviews),
       (SELECT COUNT(*) FROM order_reviews),
       CAST((SELECT COUNT(*) FROM order_reviews) AS SIGNED) - CAST((SELECT COUNT(*) FROM stg_order_reviews) AS SIGNED);

-- 2. Perbandingan total nilai transaksi (staging vs 3NF beserta selisih)
SELECT 'Total Harga (price)' AS metrik,
       (SELECT ROUND(SUM(CAST(price AS DECIMAL(12,2))), 2) FROM stg_order_items) AS total_staging,
       (SELECT ROUND(SUM(price), 2) FROM order_items) AS total_final,
       (SELECT ROUND(SUM(price), 2) FROM order_items) - (SELECT ROUND(SUM(CAST(price AS DECIMAL(12,2))), 2) FROM stg_order_items) AS selisih
UNION ALL
SELECT 'Total Ongkos Kirim (freight_value)',
       (SELECT ROUND(SUM(CAST(freight_value AS DECIMAL(12,2))), 2) FROM stg_order_items),
       (SELECT ROUND(SUM(freight_value), 2) FROM order_items),
       (SELECT ROUND(SUM(freight_value), 2) FROM order_items) - (SELECT ROUND(SUM(CAST(freight_value AS DECIMAL(12,2))), 2) FROM stg_order_items)
UNION ALL
SELECT 'Total Pembayaran (payment_value)',
       (SELECT ROUND(SUM(CAST(payment_value AS DECIMAL(12,2))), 2) FROM stg_order_payments),
       (SELECT ROUND(SUM(payment_value), 2) FROM order_payments),
       (SELECT ROUND(SUM(payment_value), 2) FROM order_payments) - (SELECT ROUND(SUM(CAST(payment_value AS DECIMAL(12,2))), 2) FROM stg_order_payments);