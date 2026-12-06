-- ============================================================================
-- FILE: 11_kapasitas_partisi.sql
-- BAB IV (4.4A): PENGELOLAAN KAPASITAS, SKALABILITAS, DAN PARTISI TABEL
-- DATABASE: olist_db
-- DBMS: MySQL 8.0 (InnoDB, utf8mb4)
-- Catatan: Skrip ini idempoten dan aman dijalankan ulang tanpa galat.
-- ============================================================================

USE olist_db;

-- ============================================================================
-- 1. UKURAN DATA DAN INDEKS SAAT INI PER TABEL (information_schema.TABLES)
-- ============================================================================
-- Perbarui statistik terlebih dahulu agar estimasi baris & ukuran akurat
ANALYZE TABLE
    geolocation, product_categories, customers, sellers, products,
    orders, order_items, order_payments, order_reviews, app_users, log_audit;

-- Rincian per tabel (urut dari total_mb terbesar)
SELECT
    table_name                                                 AS nama_tabel,
    table_rows                                                 AS jumlah_baris,
    ROUND(data_length  / 1024 / 1024, 2)                       AS data_mb,
    ROUND(index_length / 1024 / 1024, 2)                       AS indeks_mb,
    ROUND((data_length + index_length) / 1024 / 1024, 2)       AS total_mb
FROM information_schema.TABLES
WHERE table_schema = 'olist_db'
  AND table_type = 'BASE TABLE'
ORDER BY (data_length + index_length) DESC;

-- Ringkasan Total: Tabel Operasional Inti vs Seluruh Tabel (termasuk stg_*)
SELECT
    CASE
        WHEN table_name LIKE 'stg_%' THEN 'Tabel Staging (stg_*)'
        WHEN table_name = 'log_transaksi_partisi' THEN 'Tabel Uji Partisi'
        ELSE 'Tabel Inti Operasional (3NF + Keamanan)'
    END AS kelompok_tabel,
    COUNT(*)                                                   AS jumlah_tabel,
    SUM(table_rows)                                            AS total_baris_estimasi,
    ROUND(SUM(data_length)  / 1024 / 1024, 2)                  AS total_data_mb,
    ROUND(SUM(index_length) / 1024 / 1024, 2)                  AS total_indeks_mb,
    ROUND(SUM(data_length + index_length) / 1024 / 1024, 2)    AS total_mb
FROM information_schema.TABLES
WHERE table_schema = 'olist_db'
  AND table_type = 'BASE TABLE'
GROUP BY kelompok_tabel;

-- ============================================================================
-- 2. IMPLEMENTASI STRATEGI PARTISI TABEL (PARTITION BY RANGE YEAR)
-- ============================================================================
-- Memudahkan pengarsipan/penghapusan data transaksi lama per tahun tanpa
-- mengunci seluruh tabel atau memindai data tahun-tahun lain.

DROP TABLE IF EXISTS log_transaksi_partisi;

CREATE TABLE log_transaksi_partisi (
    id_transaksi  BIGINT        NOT NULL AUTO_INCREMENT,
    order_id      CHAR(32)      NOT NULL,
    tanggal       DATE          NOT NULL,
    total         DECIMAL(12,2) NOT NULL,
    PRIMARY KEY (id_transaksi, tanggal)
) ENGINE=InnoDB
PARTITION BY RANGE (YEAR(tanggal)) (
    PARTITION p2016 VALUES LESS THAN (2017),
    PARTITION p2017 VALUES LESS THAN (2018),
    PARTITION p2018 VALUES LESS THAN (2019),
    PARTITION p2025 VALUES LESS THAN (2026),
    PARTITION pmax  VALUES LESS THAN MAXVALUE
);

-- Isi dari data transaksi nyata Olist (2016-2018) untuk demonstrasi partisi
INSERT INTO log_transaksi_partisi (order_id, tanggal, total)
SELECT
    o.order_id,
    DATE(o.order_purchase_timestamp) AS tanggal,
    ROUND(SUM(op.payment_value), 2)  AS total
FROM orders o
INNER JOIN order_payments op ON o.order_id = op.order_id
GROUP BY o.order_id, DATE(o.order_purchase_timestamp)
LIMIT 10000;

ANALYZE TABLE log_transaksi_partisi;

-- Bukti 1: Distribusi baris di setiap partisi tahun
SELECT
    PARTITION_NAME        AS nama_partisi,
    PARTITION_DESCRIPTION AS batas_kurang_dari,
    TABLE_ROWS            AS estimasi_baris,
    ROUND(DATA_LENGTH / 1024, 2) AS data_kb
FROM information_schema.PARTITIONS
WHERE TABLE_SCHEMA = 'olist_db'
  AND TABLE_NAME   = 'log_transaksi_partisi'
ORDER BY PARTITION_ORDINAL_POSITION;

-- Bukti 2: Partition Pruning — query tahun 2018 hanya menyentuh partisi p2018
EXPLAIN
SELECT COUNT(*) AS jumlah_transaksi_2018, ROUND(SUM(total), 2) AS total_2018
FROM log_transaksi_partisi
WHERE tanggal BETWEEN '2018-01-01' AND '2018-12-31';
