USE olist_db;

INSERT INTO geolocation (
    zip_code_prefix, geolocation_lat, geolocation_lng, geolocation_city, geolocation_state
)
SELECT
    CAST(zip_code_prefix AS UNSIGNED),
    CAST(geolocation_lat AS DECIMAL(10,7)),
    CAST(geolocation_lng AS DECIMAL(10,7)),
    geolocation_city,
    geolocation_state
FROM stg_geolocation;

INSERT INTO product_categories (
    product_category_name, product_category_name_english
)
SELECT
    product_category_name,
    product_category_name_english
FROM stg_product_categories;

INSERT INTO customers (
    customer_unique_id, customer_zip_code_prefix
)
SELECT
    customer_unique_id,
    CAST(customer_zip_code_prefix AS UNSIGNED)
FROM stg_customers;

INSERT INTO sellers (
    seller_id, seller_zip_code_prefix
)
SELECT
    seller_id,
    CAST(seller_zip_code_prefix AS UNSIGNED)
FROM stg_sellers;

INSERT INTO products (
    product_id, product_category_name, product_name_length, product_description_length,
    product_photos_qty, product_weight_g, product_length_cm, product_height_cm, product_width_cm
)
SELECT
    product_id,
    product_category_name,
    CAST(product_name_length AS UNSIGNED),
    CAST(product_description_length AS UNSIGNED),
    CAST(product_photos_qty AS UNSIGNED),
    CAST(product_weight_g AS UNSIGNED),
    CAST(product_length_cm AS UNSIGNED),
    CAST(product_height_cm AS UNSIGNED),
    CAST(product_width_cm AS UNSIGNED)
FROM stg_products;

INSERT INTO orders (
    order_id, customer_unique_id, order_status, order_purchase_timestamp,
    order_approved_at, order_delivered_carrier_date,
    order_delivered_customer_date, order_estimated_delivery_date
)
SELECT
    order_id,
    customer_unique_id,
    order_status,
    STR_TO_DATE(order_purchase_timestamp, '%Y-%m-%d %H:%i:%s'),
    STR_TO_DATE(order_approved_at, '%Y-%m-%d %H:%i:%s'),
    STR_TO_DATE(order_delivered_carrier_date, '%Y-%m-%d %H:%i:%s'),
    STR_TO_DATE(order_delivered_customer_date, '%Y-%m-%d %H:%i:%s'),
    STR_TO_DATE(order_estimated_delivery_date, '%Y-%m-%d %H:%i:%s')
FROM stg_orders;

INSERT INTO order_items (
    order_id, order_item_id, product_id, seller_id,
    shipping_limit_date, price, freight_value
)
SELECT
    order_id,
    CAST(order_item_id AS UNSIGNED),
    product_id,
    seller_id,
    STR_TO_DATE(shipping_limit_date, '%Y-%m-%d %H:%i:%s'),
    CAST(price AS DECIMAL(10,2)),
    CAST(freight_value AS DECIMAL(10,2))
FROM stg_order_items;

INSERT INTO order_payments (
    order_id, payment_sequential, payment_type, payment_installments, payment_value
)
SELECT
    order_id,
    CAST(payment_sequential AS UNSIGNED),
    payment_type,
    CAST(payment_installments AS UNSIGNED),
    CAST(payment_value AS DECIMAL(10,2))
FROM stg_order_payments;

INSERT INTO order_reviews (
    review_id, order_id, review_score, review_comment_title,
    review_comment_message, review_creation_date, review_answer_timestamp
)
SELECT
    review_id,
    order_id,
    CAST(review_score AS UNSIGNED),
    review_comment_title,
    review_comment_message,
    STR_TO_DATE(review_creation_date, '%Y-%m-%d %H:%i:%s'),
    STR_TO_DATE(review_answer_timestamp, '%Y-%m-%d %H:%i:%s')
FROM stg_order_reviews;

-- Validasi pasca-ETL: pengecekan nilai NULL dan penandaan anomali audit yang dipertahankan
SELECT 'geolocation: koordinat lat/lng NULL' AS pemeriksaan, COUNT(*) AS jumlah_baris
FROM geolocation WHERE geolocation_lat IS NULL
UNION ALL
SELECT 'products: kategori uncategorized', COUNT(*)
FROM products WHERE product_category_name = 'uncategorized'
UNION ALL
SELECT 'products: product_weight_g NULL', COUNT(*)
FROM products WHERE product_weight_g IS NULL
UNION ALL
SELECT 'orders: order_approved_at NULL', COUNT(*)
FROM orders WHERE order_approved_at IS NULL
UNION ALL
SELECT 'orders: order_delivered_carrier_date NULL', COUNT(*)
FROM orders WHERE order_delivered_carrier_date IS NULL
UNION ALL
SELECT 'orders: order_delivered_customer_date NULL', COUNT(*)
FROM orders WHERE order_delivered_customer_date IS NULL
UNION ALL
SELECT 'orders: anomali delivered_customer < delivered_carrier', COUNT(*)
FROM orders WHERE order_delivered_customer_date < order_delivered_carrier_date
UNION ALL
SELECT 'orders: anomali delivered_carrier < approved_at', COUNT(*)
FROM orders WHERE order_delivered_carrier_date < order_approved_at
UNION ALL
SELECT 'orders: pesanan tanpa item (LEFT JOIN)', COUNT(*)
FROM orders o LEFT JOIN order_items i ON o.order_id = i.order_id
WHERE i.order_id IS NULL
UNION ALL
SELECT 'orders: pesanan tanpa pembayaran (LEFT JOIN)', COUNT(*)
FROM orders o LEFT JOIN order_payments p ON o.order_id = p.order_id
WHERE p.order_id IS NULL
UNION ALL
SELECT 'order_payments: payment_value = 0.00', COUNT(*)
FROM order_payments WHERE payment_value = 0.00
UNION ALL
SELECT 'order_payments: payment_installments = 0', COUNT(*)
FROM order_payments WHERE payment_installments = 0
UNION ALL
SELECT 'order_payments: payment_type = not_defined', COUNT(*)
FROM order_payments WHERE payment_type = 'not_defined';