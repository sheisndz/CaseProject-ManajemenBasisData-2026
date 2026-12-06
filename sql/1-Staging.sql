USE olist_db;

DROP TABLE IF EXISTS
    stg_order_reviews, stg_order_payments, stg_order_items,
    stg_orders, stg_products, stg_sellers, stg_customers,
    stg_product_categories, stg_geolocation;

CREATE TABLE stg_geolocation (
    zip_code_prefix    VARCHAR(10),
    geolocation_lat    VARCHAR(30),
    geolocation_lng    VARCHAR(30),
    geolocation_city   VARCHAR(60),
    geolocation_state  VARCHAR(10)
);

CREATE TABLE stg_product_categories (
    product_category_name          VARCHAR(80),
    product_category_name_english  VARCHAR(80)
);

CREATE TABLE stg_customers (
    customer_unique_id        VARCHAR(40),
    customer_zip_code_prefix  VARCHAR(10)
);

CREATE TABLE stg_sellers (
    seller_id               VARCHAR(40),
    seller_zip_code_prefix  VARCHAR(10)
);

CREATE TABLE stg_products (
    product_id                  VARCHAR(40),
    product_category_name       VARCHAR(80),
    product_name_length         VARCHAR(15),
    product_description_length  VARCHAR(15),
    product_photos_qty          VARCHAR(15),
    product_weight_g            VARCHAR(20),
    product_length_cm           VARCHAR(15),
    product_height_cm           VARCHAR(15),
    product_width_cm            VARCHAR(15)
);

CREATE TABLE stg_orders (
    order_id                       VARCHAR(40),
    customer_unique_id             VARCHAR(40),
    order_status                   VARCHAR(30),
    order_purchase_timestamp       VARCHAR(30),
    order_approved_at              VARCHAR(30),
    order_delivered_carrier_date   VARCHAR(30),
    order_delivered_customer_date  VARCHAR(30),
    order_estimated_delivery_date  VARCHAR(30)
);

CREATE TABLE stg_order_items (
    order_id             VARCHAR(40),
    order_item_id        VARCHAR(15),
    product_id           VARCHAR(40),
    seller_id            VARCHAR(40),
    shipping_limit_date  VARCHAR(30),
    price                VARCHAR(25),
    freight_value        VARCHAR(25)
);

CREATE TABLE stg_order_payments (
    order_id              VARCHAR(40),
    payment_sequential    VARCHAR(15),
    payment_type          VARCHAR(30),
    payment_installments  VARCHAR(15),
    payment_value         VARCHAR(25)
);

CREATE TABLE stg_order_reviews (
    review_id                VARCHAR(40),
    order_id                 VARCHAR(40),
    review_score             VARCHAR(10),
    review_comment_title     VARCHAR(150),
    review_comment_message   TEXT,
    review_creation_date     VARCHAR(30),
    review_answer_timestamp  VARCHAR(30)
);

SHOW TABLES LIKE 'stg_%';