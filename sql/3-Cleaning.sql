USE olist_db;

-- Nonaktifkan safe updates sementara pada sesi untuk pembersihan massal di staging
SET SQL_SAFE_UPDATES = 0;

-- Pembersihan spasi dan nilai kosong pada stg_geolocation
UPDATE stg_geolocation
SET zip_code_prefix   = TRIM(zip_code_prefix),
    geolocation_lat   = NULLIF(TRIM(geolocation_lat), ''),
    geolocation_lng   = NULLIF(TRIM(geolocation_lng), ''),
    geolocation_city  = NULLIF(TRIM(geolocation_city), ''),
    geolocation_state = NULLIF(TRIM(geolocation_state), '');

-- Pembersihan stg_product_categories, stg_customers, dan stg_sellers
UPDATE stg_product_categories
SET product_category_name         = TRIM(product_category_name),
    product_category_name_english = TRIM(product_category_name_english);

UPDATE stg_customers
SET customer_unique_id       = TRIM(customer_unique_id),
    customer_zip_code_prefix = TRIM(customer_zip_code_prefix);

UPDATE stg_sellers
SET seller_id              = TRIM(seller_id),
    seller_zip_code_prefix = TRIM(seller_zip_code_prefix);

-- Penanganan kategori kosong ('uncategorized'), berat 0 g -> NULL, dan atribut NULL pada stg_products
UPDATE stg_products
SET product_id                 = TRIM(product_id),
    product_category_name      = COALESCE(NULLIF(TRIM(product_category_name), ''), 'uncategorized'),
    product_name_length        = NULLIF(TRIM(product_name_length), ''),
    product_description_length = NULLIF(TRIM(product_description_length), ''),
    product_photos_qty         = NULLIF(TRIM(product_photos_qty), ''),
    product_weight_g           = CASE
                                     WHEN TRIM(product_weight_g) IN ('', '0') THEN NULL
                                     ELSE TRIM(product_weight_g)
                                 END,
    product_length_cm          = NULLIF(TRIM(product_length_cm), ''),
    product_height_cm          = NULLIF(TRIM(product_height_cm), ''),
    product_width_cm           = NULLIF(TRIM(product_width_cm), '');

-- Konversi timestamp kosong menjadi NULL pada stg_orders
UPDATE stg_orders
SET order_id                      = TRIM(order_id),
    customer_unique_id            = TRIM(customer_unique_id),
    order_status                  = TRIM(order_status),
    order_purchase_timestamp      = TRIM(order_purchase_timestamp),
    order_approved_at             = NULLIF(TRIM(order_approved_at), ''),
    order_delivered_carrier_date  = NULLIF(TRIM(order_delivered_carrier_date), ''),
    order_delivered_customer_date = NULLIF(TRIM(order_delivered_customer_date), ''),
    order_estimated_delivery_date = TRIM(order_estimated_delivery_date);

-- Pembersihan spasi pada stg_order_items dan stg_order_payments
UPDATE stg_order_items
SET order_id            = TRIM(order_id),
    order_item_id       = TRIM(order_item_id),
    product_id          = TRIM(product_id),
    seller_id           = TRIM(seller_id),
    shipping_limit_date = TRIM(shipping_limit_date),
    price               = TRIM(price),
    freight_value       = TRIM(freight_value);

UPDATE stg_order_payments
SET order_id             = TRIM(order_id),
    payment_sequential   = TRIM(payment_sequential),
    payment_type         = TRIM(payment_type),
    payment_installments = TRIM(payment_installments),
    payment_value        = TRIM(payment_value);

-- Konversi judul dan isi komentar kosong menjadi NULL pada stg_order_reviews
UPDATE stg_order_reviews
SET review_id               = TRIM(review_id),
    order_id                = TRIM(order_id),
    review_score            = TRIM(review_score),
    review_comment_title    = NULLIF(TRIM(review_comment_title), ''),
    review_comment_message  = NULLIF(TRIM(review_comment_message), ''),
    review_creation_date    = TRIM(review_creation_date),
    review_answer_timestamp = TRIM(review_answer_timestamp);

SET SQL_SAFE_UPDATES = 1;

-- Validasi hasil pembersihan pada tabel staging
SELECT 'stg_geolocation: koordinat NULL' AS pemeriksaan, COUNT(*) AS jumlah_baris
FROM stg_geolocation WHERE geolocation_lat IS NULL OR geolocation_lng IS NULL
UNION ALL
SELECT 'stg_products: kategori uncategorized', COUNT(*)
FROM stg_products WHERE product_category_name = 'uncategorized'
UNION ALL
SELECT 'stg_products: berat produk NULL (termasuk ex-0 g)', COUNT(*)
FROM stg_products WHERE product_weight_g IS NULL
UNION ALL
SELECT 'stg_orders: masih ada string kosong pada tanggal', COUNT(*)
FROM stg_orders
WHERE order_approved_at = ''
   OR order_delivered_carrier_date = ''
   OR order_delivered_customer_date = ''
UNION ALL
SELECT 'stg_order_reviews: judul komentar NULL', COUNT(*)
FROM stg_order_reviews WHERE review_comment_title IS NULL
UNION ALL
SELECT 'stg_order_reviews: isi komentar NULL', COUNT(*)
FROM stg_order_reviews WHERE review_comment_message IS NULL;