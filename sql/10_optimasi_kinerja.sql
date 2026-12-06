-- ============================================================================
-- FILE: 10_optimasi_kinerja.sql
-- BAB IV (4.3): OPTIMASI KINERJA BASIS DATA (PERFORMANCE OPTIMIZATION)
-- DATABASE: olist_db (orders ~99.438 baris, order_items ~112.647 baris)
-- DBMS: MySQL 8.0 (InnoDB, utf8mb4)
-- Catatan:
--   1. Skrip ini bersifat idempoten dan aman dijalankan ulang tanpa galat.
--   2. Jalankan tiap blok (SEBELUM vs SESUDAH) di editor SQL untuk mengambil
--      screenshot EXPLAIN ANALYZE dan Handler_read%.
--   3. Untuk pengukuran rata-rata waktu 10x eksekusi otomatis tanpa hitung manual,
--      jalankan scripts/ukur_optimasi.ps1 di terminal.
-- ============================================================================

USE olist_db;


-- Helper idempoten untuk menghapus indeks hanya jika sudah ada
DROP PROCEDURE IF EXISTS sp_drop_index_jika_ada;
DELIMITER //
CREATE PROCEDURE sp_drop_index_jika_ada(IN p_tabel VARCHAR(64), IN p_indeks VARCHAR(64))
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.STATISTICS
        WHERE TABLE_SCHEMA = 'olist_db'
          AND TABLE_NAME = p_tabel
          AND INDEX_NAME = p_indeks
    ) THEN
        SET @ddl = CONCAT('DROP INDEX ', p_indeks, ' ON ', p_tabel);
        PREPARE stmt FROM @ddl;
        EXECUTE stmt;
        DEALLOCATE PREPARE stmt;
    END IF;
END //
DELIMITER ;

-- ============================================================================
-- BAGIAN 1: VERIFIKASI VOLUME DATA (> 5.000 BARIS) & KONFIGURASI DBMS
-- ============================================================================
SELECT 'orders' AS tabel, COUNT(*) AS jumlah_baris FROM orders
UNION ALL
SELECT 'order_items', COUNT(*) FROM order_items;

SHOW VARIABLES WHERE Variable_name IN ('innodb_buffer_pool_size', 'innodb_flush_log_at_trx_commit');

-- ============================================================================
-- BAGIAN 2: BASELINE SEBELUM OPTIMASI (TANPA INDEKS TAMBAHAN)
-- ============================================================================
CALL sp_drop_index_jika_ada('orders',      'idx_orders_status_purchase');
CALL sp_drop_index_jika_ada('orders',      'idx_orders_purchase_ts');
CALL sp_drop_index_jika_ada('order_items', 'idx_order_items_order_price');
CALL sp_drop_index_jika_ada('order_items', 'idx_order_items_price_seller');

ANALYZE TABLE orders, order_items;

-- --- Q1 Sebelum: Filter status 'canceled' + tanggal + ORDER BY (WHERE + ORDER BY) ---
EXPLAIN
SELECT order_id, customer_unique_id, order_status, order_purchase_timestamp
FROM orders
WHERE order_status = 'canceled'
  AND order_purchase_timestamp >= '2018-01-01 00:00:00'
ORDER BY order_purchase_timestamp DESC
LIMIT 20;

EXPLAIN ANALYZE
SELECT order_id, customer_unique_id, order_status, order_purchase_timestamp
FROM orders
WHERE order_status = 'canceled'
  AND order_purchase_timestamp >= '2018-01-01 00:00:00'
ORDER BY order_purchase_timestamp DESC
LIMIT 20;

FLUSH STATUS;
SELECT order_id, customer_unique_id, order_status, order_purchase_timestamp
FROM orders
WHERE order_status = 'canceled'
  AND order_purchase_timestamp >= '2018-01-01 00:00:00'
ORDER BY order_purchase_timestamp DESC
LIMIT 20;
SHOW SESSION STATUS LIKE 'Handler_read%';

-- --- Q2 Sebelum: JOIN orders & order_items rentang 1 minggu + ORDER BY price ---
EXPLAIN ANALYZE
SELECT o.order_id, o.order_purchase_timestamp, oi.product_id, oi.price, oi.freight_value
FROM orders o
INNER JOIN order_items oi ON o.order_id = oi.order_id
WHERE o.order_purchase_timestamp BETWEEN '2018-08-01 00:00:00' AND '2018-08-07 23:59:59'
  AND o.order_status = 'delivered'
ORDER BY oi.price DESC
LIMIT 20;

-- --- Q3 Sebelum: Agregasi GROUP BY omzet penjual untuk item >= 1000 ---
EXPLAIN ANALYZE
SELECT seller_id, COUNT(*) AS total_item, ROUND(SUM(price), 2) AS total_omzet
FROM order_items
WHERE price >= 1000.00
GROUP BY seller_id
ORDER BY total_omzet DESC
LIMIT 20;

-- --- Q4 Sebelum: Filter bulanan non-SARGable menggunakan DATE_FORMAT() ---
EXPLAIN ANALYZE
SELECT COUNT(*) AS jumlah_pesanan,
       MIN(order_purchase_timestamp) AS awal,
       MAX(order_purchase_timestamp) AS akhir
FROM orders
WHERE DATE_FORMAT(order_purchase_timestamp, '%Y-%m') = '2018-08';

-- ============================================================================
-- BAGIAN 3: PENERAPAN OPTIMASI SATU PER SATU (INDEKS & QUERY REWRITE)
-- ============================================================================

-- 3.1 Indeks komposit untuk Q1 & Q2 (filter status + rentang tanggal + urut)
CREATE INDEX idx_orders_status_purchase
    ON orders (order_status, order_purchase_timestamp);

-- 3.2 Covering index pada order_items untuk Q2 (JOIN + harga)
CREATE INDEX idx_order_items_order_price
    ON order_items (order_id, price, product_id, freight_value);

-- 3.3 Covering index pada order_items untuk Q3 (filter price >= 1000 + GROUP BY seller_id)
CREATE INDEX idx_order_items_price_seller
    ON order_items (price, seller_id);

-- 3.4 Indeks kolom tanggal pada orders untuk Q4 (dipadukan dengan Query Rewrite)
CREATE INDEX idx_orders_purchase_ts
    ON orders (order_purchase_timestamp);

-- Perbarui statistik optimizer setelah penambahan indeks
ANALYZE TABLE orders, order_items;

-- ============================================================================
-- BAGIAN 4: VERIFIKASI SESUDAH OPTIMASI (EXPLAIN ANALYZE & HANDLER_READ)
-- ============================================================================

-- --- Q1 Sesudah: type berubah menjadi range, rows turun drastis, filesort hilang ---
EXPLAIN
SELECT order_id, customer_unique_id, order_status, order_purchase_timestamp
FROM orders
WHERE order_status = 'canceled'
  AND order_purchase_timestamp >= '2018-01-01 00:00:00'
ORDER BY order_purchase_timestamp DESC
LIMIT 20;

EXPLAIN ANALYZE
SELECT order_id, customer_unique_id, order_status, order_purchase_timestamp
FROM orders
WHERE order_status = 'canceled'
  AND order_purchase_timestamp >= '2018-01-01 00:00:00'
ORDER BY order_purchase_timestamp DESC
LIMIT 20;

FLUSH STATUS;
SELECT order_id, customer_unique_id, order_status, order_purchase_timestamp
FROM orders
WHERE order_status = 'canceled'
  AND order_purchase_timestamp >= '2018-01-01 00:00:00'
ORDER BY order_purchase_timestamp DESC
LIMIT 20;
SHOW SESSION STATUS LIKE 'Handler_read%';

-- --- Q2 Sesudah: orders scan selektif + covering index order_items ---
EXPLAIN ANALYZE
SELECT o.order_id, o.order_purchase_timestamp, oi.product_id, oi.price, oi.freight_value
FROM orders o
INNER JOIN order_items oi ON o.order_id = oi.order_id
WHERE o.order_purchase_timestamp BETWEEN '2018-08-01 00:00:00' AND '2018-08-07 23:59:59'
  AND o.order_status = 'delivered'
ORDER BY oi.price DESC
LIMIT 20;

-- --- Q3 Sesudah: Covering index scan (Using index) pada order_items ---
EXPLAIN ANALYZE
SELECT seller_id, COUNT(*) AS total_item, ROUND(SUM(price), 2) AS total_omzet
FROM order_items
WHERE price >= 1000.00
GROUP BY seller_id
ORDER BY total_omzet DESC
LIMIT 20;

-- --- Q4 Tahap Indeks saja (tetap scan penuh karena fungsi DATE_FORMAT membungkus kolom) ---
EXPLAIN ANALYZE
SELECT COUNT(*) AS jumlah_pesanan,
       MIN(order_purchase_timestamp) AS awal,
       MAX(order_purchase_timestamp) AS akhir
FROM orders
WHERE DATE_FORMAT(order_purchase_timestamp, '%Y-%m') = '2018-08';

-- --- Q4 Tahap Query Rewrite SARGable (indeks terpakai optimal: range + Using index) ---
EXPLAIN ANALYZE
SELECT COUNT(*) AS jumlah_pesanan,
       MIN(order_purchase_timestamp) AS awal,
       MAX(order_purchase_timestamp) AS akhir
FROM orders
WHERE order_purchase_timestamp >= '2018-08-01 00:00:00'
  AND order_purchase_timestamp <  '2018-09-01 00:00:00';

-- ============================================================================
-- BAGIAN 5: UKURAN DATA VS INDEKS (BAHAN ANALISIS TRADE-OFF)
-- ============================================================================
SELECT table_name,
       table_rows,
       ROUND(data_length  / 1024 / 1024, 2) AS data_mb,
       ROUND(index_length / 1024 / 1024, 2) AS indeks_mb
FROM information_schema.TABLES
WHERE table_schema = 'olist_db'
  AND table_name IN ('orders', 'order_items')
ORDER BY table_name;

DROP PROCEDURE IF EXISTS sp_drop_index_jika_ada;
