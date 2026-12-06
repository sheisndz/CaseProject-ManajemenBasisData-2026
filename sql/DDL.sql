-- Active: 1775381181587@@127.0.0.1@3306@olist_db
DROP DATABASE IF EXISTS olist_db;
CREATE DATABASE olist_db
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;

USE olist_db;

-- 1. Tabel geolocation (referensi kode pos, koordinat, kota, dan negara bagian)
CREATE TABLE geolocation (
    zip_code_prefix    INT           NOT NULL,
    geolocation_lat    DECIMAL(10,7) NULL DEFAULT NULL,
    geolocation_lng    DECIMAL(10,7) NULL DEFAULT NULL,
    geolocation_city   VARCHAR(50)   NULL DEFAULT NULL,
    geolocation_state  CHAR(2)       NULL DEFAULT NULL,
    CONSTRAINT pk_geolocation PRIMARY KEY (zip_code_prefix)
) ENGINE=InnoDB;

-- 2. Tabel product_categories (referensi kategori produk PT dan terjemahan EN)
CREATE TABLE product_categories (
    product_category_name          VARCHAR(60) NOT NULL,
    product_category_name_english  VARCHAR(60) NOT NULL,
    CONSTRAINT pk_product_categories PRIMARY KEY (product_category_name)
) ENGINE=InnoDB;

-- 3. Tabel customers (pelanggan unik berdasarkan customer_unique_id)
CREATE TABLE customers (
    customer_unique_id        CHAR(32) NOT NULL,
    customer_zip_code_prefix  INT      NOT NULL,
    CONSTRAINT pk_customers PRIMARY KEY (customer_unique_id),
    CONSTRAINT fk_customers_geolocation FOREIGN KEY (customer_zip_code_prefix)
        REFERENCES geolocation (zip_code_prefix)
        ON UPDATE CASCADE
        ON DELETE RESTRICT
) ENGINE=InnoDB;

-- 4. Tabel sellers (penjual)
CREATE TABLE sellers (
    seller_id               CHAR(32) NOT NULL,
    seller_zip_code_prefix  INT      NOT NULL,
    CONSTRAINT pk_sellers PRIMARY KEY (seller_id),
    CONSTRAINT fk_sellers_geolocation FOREIGN KEY (seller_zip_code_prefix)
        REFERENCES geolocation (zip_code_prefix)
        ON UPDATE CASCADE
        ON DELETE RESTRICT
) ENGINE=InnoDB;

-- 5. Tabel products (katalog produk)
CREATE TABLE products (
    product_id                  CHAR(32)          NOT NULL,
    product_category_name       VARCHAR(60)       NOT NULL DEFAULT 'uncategorized',
    product_name_length         SMALLINT UNSIGNED NULL DEFAULT NULL,
    product_description_length  SMALLINT UNSIGNED NULL DEFAULT NULL,
    product_photos_qty          TINYINT UNSIGNED  NULL DEFAULT NULL,
    product_weight_g            INT UNSIGNED      NULL DEFAULT NULL,
    product_length_cm           SMALLINT UNSIGNED NULL DEFAULT NULL,
    product_height_cm           SMALLINT UNSIGNED NULL DEFAULT NULL,
    product_width_cm            SMALLINT UNSIGNED NULL DEFAULT NULL,
    CONSTRAINT pk_products PRIMARY KEY (product_id),
    CONSTRAINT fk_products_category FOREIGN KEY (product_category_name)
        REFERENCES product_categories (product_category_name)
        ON UPDATE CASCADE
        ON DELETE RESTRICT
) ENGINE=InnoDB;

-- 6. Tabel orders (transaksi pesanan utama)
CREATE TABLE orders (
    order_id                       CHAR(32)    NOT NULL,
    customer_unique_id             CHAR(32)    NOT NULL,
    order_status                   VARCHAR(20) NOT NULL DEFAULT 'created',
    order_purchase_timestamp       DATETIME    NOT NULL,
    order_approved_at              DATETIME    NULL DEFAULT NULL,
    order_delivered_carrier_date   DATETIME    NULL DEFAULT NULL,
    order_delivered_customer_date  DATETIME    NULL DEFAULT NULL,
    order_estimated_delivery_date  DATETIME    NOT NULL,
    CONSTRAINT pk_orders PRIMARY KEY (order_id),
    CONSTRAINT fk_orders_customer FOREIGN KEY (customer_unique_id)
        REFERENCES customers (customer_unique_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,
    CONSTRAINT chk_orders_status CHECK (
        order_status IN (
            'created', 'approved', 'invoiced', 'processing',
            'shipped', 'delivered', 'canceled', 'unavailable'
        )
    )
) ENGINE=InnoDB;

-- 7. Tabel order_items (detail item pada setiap pesanan)
CREATE TABLE order_items (
    order_id             CHAR(32)          NOT NULL,
    order_item_id        SMALLINT UNSIGNED NOT NULL,
    product_id           CHAR(32)          NOT NULL,
    seller_id            CHAR(32)          NOT NULL,
    shipping_limit_date  DATETIME          NOT NULL,
    price                DECIMAL(10,2)     NOT NULL,
    freight_value        DECIMAL(10,2)     NOT NULL DEFAULT 0.00,
    CONSTRAINT pk_order_items PRIMARY KEY (order_id, order_item_id),
    CONSTRAINT fk_order_items_order FOREIGN KEY (order_id)
        REFERENCES orders (order_id)
        ON UPDATE CASCADE
        ON DELETE CASCADE,
    CONSTRAINT fk_order_items_product FOREIGN KEY (product_id)
        REFERENCES products (product_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,
    CONSTRAINT fk_order_items_seller FOREIGN KEY (seller_id)
        REFERENCES sellers (seller_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,
    CONSTRAINT chk_order_items_price CHECK (price >= 0),
    CONSTRAINT chk_order_items_freight CHECK (freight_value >= 0)
) ENGINE=InnoDB;

-- 8. Tabel order_payments (rincian pembayaran setiap pesanan)
CREATE TABLE order_payments (
    order_id              CHAR(32)          NOT NULL,
    payment_sequential    SMALLINT UNSIGNED NOT NULL,
    payment_type          VARCHAR(20)       NOT NULL,
    payment_installments  TINYINT UNSIGNED  NOT NULL DEFAULT 1,
    payment_value         DECIMAL(10,2)     NOT NULL DEFAULT 0.00,
    CONSTRAINT pk_order_payments PRIMARY KEY (order_id, payment_sequential),
    CONSTRAINT fk_order_payments_order FOREIGN KEY (order_id)
        REFERENCES orders (order_id)
        ON UPDATE CASCADE
        ON DELETE CASCADE,
    CONSTRAINT chk_order_payments_type CHECK (
        payment_type IN ('credit_card', 'boleto', 'voucher', 'debit_card', 'not_defined')
    ),
    CONSTRAINT chk_order_payments_value CHECK (payment_value >= 0)
) ENGINE=InnoDB;

-- 9. Tabel order_reviews (ulasan pelanggan; PK komposit review_id + order_id)
CREATE TABLE order_reviews (
    review_id                CHAR(32)         NOT NULL,
    order_id                 CHAR(32)         NOT NULL,
    review_score             TINYINT UNSIGNED NOT NULL,
    review_comment_title     VARCHAR(100)     NULL DEFAULT NULL,
    review_comment_message   TEXT             NULL DEFAULT NULL,
    review_creation_date     DATETIME         NOT NULL,
    review_answer_timestamp  DATETIME         NOT NULL,
    CONSTRAINT pk_order_reviews PRIMARY KEY (review_id, order_id),
    CONSTRAINT fk_order_reviews_order FOREIGN KEY (order_id)
        REFERENCES orders (order_id)
        ON UPDATE CASCADE
        ON DELETE CASCADE,
    CONSTRAINT chk_order_reviews_score CHECK (review_score BETWEEN 1 AND 5)
) ENGINE=InnoDB;

SHOW TABLES;
DESCRIBE geolocation;
DESCRIBE product_categories;
DESCRIBE customers;
DESCRIBE sellers;
DESCRIBE products;
DESCRIBE orders;
DESCRIBE order_items;
DESCRIBE order_payments;
DESCRIBE order_reviews;