-- ============================================================================
-- FILE: 05_view_proc_trigger_tx.sql
-- PERAN: Orang 2 - Query & Logic Developer (Sub-bab 3.5)
-- DATABASE: olist_db (Skema 3NF 9 Tabel sesuai Bab 2.6 & 2.7)
-- DBMS: MySQL 8.0 (InnoDB, utf8mb4)
-- Catatan: Skrip ini idempoten dan dapat dijalankan ulang dari awal tanpa galat.
-- ============================================================================

USE olist_db;

-- ----------------------------------------------------------------------------
-- 1. VIEW TERAGREGASI (Sesuai Tabel 6 Bab 2.3 & K-06 Bab 2.4)
--    Menyediakan ringkasan bagi Manajer/Analis tanpa mengekspos identitas
--    atau lokasi rinci pelanggan (customer_unique_id / zip_code_prefix).
-- ----------------------------------------------------------------------------

-- View 1: Ringkasan penjualan bulanan per status pesanan
CREATE OR REPLACE VIEW v_ringkasan_penjualan AS
SELECT
    DATE_FORMAT(o.order_purchase_timestamp, '%Y-%m') AS bulan,
    o.order_status,
    COUNT(DISTINCT o.order_id) AS jumlah_pesanan,
    COALESCE(SUM(oi_agg.jumlah_item), 0) AS total_item,
    ROUND(COALESCE(SUM(oi_agg.subtotal_harga), 0), 2) AS total_penjualan,
    ROUND(COALESCE(SUM(oi_agg.subtotal_ongkir), 0), 2) AS total_ongkir,
    ROUND(COALESCE(SUM(oi_agg.subtotal_harga + oi_agg.subtotal_ongkir), 0), 2) AS total_gmv,
    ROUND(AVG(rev_agg.rata_skor), 2) AS rata_rata_skor_ulasan
FROM orders o
LEFT JOIN (
    SELECT
        order_id,
        COUNT(*) AS jumlah_item,
        SUM(price) AS subtotal_harga,
        SUM(freight_value) AS subtotal_ongkir
    FROM order_items
    GROUP BY order_id
) oi_agg ON o.order_id = oi_agg.order_id
LEFT JOIN (
    SELECT
        order_id,
        AVG(review_score) AS rata_skor
    FROM order_reviews
    GROUP BY order_id
) rev_agg ON o.order_id = rev_agg.order_id
GROUP BY DATE_FORMAT(o.order_purchase_timestamp, '%Y-%m'), o.order_status;

-- View 2: Ringkasan kinerja penjual per negara bagian
CREATE OR REPLACE VIEW v_kinerja_penjual AS
SELECT
    s.seller_id,
    g.geolocation_state AS negara_bagian_penjual,
    COUNT(DISTINCT oi.order_id) AS jumlah_pesanan,
    COUNT(*) AS jumlah_item_terjual,
    ROUND(SUM(oi.price), 2) AS total_omzet,
    ROUND(AVG(oi.price), 2) AS rata_rata_harga,
    ROUND(AVG(rev_agg.rata_skor), 2) AS rata_rata_skor_ulasan
FROM sellers s
INNER JOIN geolocation g ON s.seller_zip_code_prefix = g.zip_code_prefix
INNER JOIN order_items oi ON s.seller_id = oi.seller_id
LEFT JOIN (
    SELECT
        order_id,
        AVG(review_score) AS rata_skor
    FROM order_reviews
    GROUP BY order_id
) rev_agg ON oi.order_id = rev_agg.order_id
GROUP BY s.seller_id, g.geolocation_state;

-- Uji View
SELECT * FROM v_ringkasan_penjualan
ORDER BY bulan DESC, jumlah_pesanan DESC
LIMIT 10;

SELECT * FROM v_kinerja_penjual
ORDER BY total_omzet DESC
LIMIT 10;

-- ----------------------------------------------------------------------------
-- 2. FUNCTION: Menghitung total tagihan (harga + ongkos kirim) per pesanan
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS fn_total_tagihan_pesanan;

DELIMITER //
CREATE FUNCTION fn_total_tagihan_pesanan(p_order_id CHAR(32))
RETURNS DECIMAL(12,2)
DETERMINISTIC
READS SQL DATA
BEGIN
    DECLARE v_total DECIMAL(12,2);
    SELECT COALESCE(SUM(price + freight_value), 0.00)
    INTO v_total
    FROM order_items
    WHERE order_id = p_order_id;
    RETURN v_total;
END //
DELIMITER ;

-- Uji Function
SELECT
    order_id,
    order_status,
    fn_total_tagihan_pesanan(order_id) AS total_tagihan
FROM orders
LIMIT 5;

-- ----------------------------------------------------------------------------
-- 3. STORED PROCEDURE: Laporan penjualan per kategori pada rentang tanggal (K-05)
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_laporan_penjualan_periode;

DELIMITER //
CREATE PROCEDURE sp_laporan_penjualan_periode(
    IN p_tgl_mulai DATETIME,
    IN p_tgl_selesai DATETIME
)
BEGIN
    SELECT
        pc.product_category_name_english AS kategori,
        COUNT(DISTINCT o.order_id) AS jumlah_pesanan,
        COUNT(*) AS jumlah_item,
        ROUND(SUM(oi.price), 2) AS total_penjualan,
        ROUND(SUM(oi.freight_value), 2) AS total_ongkir,
        ROUND(SUM(oi.price + oi.freight_value), 2) AS total_gmv
    FROM orders o
    INNER JOIN order_items oi ON o.order_id = oi.order_id
    INNER JOIN products p ON oi.product_id = p.product_id
    INNER JOIN product_categories pc ON p.product_category_name = pc.product_category_name
    WHERE o.order_purchase_timestamp BETWEEN p_tgl_mulai AND p_tgl_selesai
      AND o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY pc.product_category_name_english
    ORDER BY total_penjualan DESC
    LIMIT 10;
END //
DELIMITER ;

-- Uji Stored Procedure
CALL sp_laporan_penjualan_periode('2018-01-01 00:00:00', '2018-03-31 23:59:59');

-- ----------------------------------------------------------------------------
-- 4. TABEL LOG_AUDIT & TRIGGER VALIDASI / AUDIT (Bab 2.3 & K-05 Bab 2.4)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS log_audit (
    id          INT AUTO_INCREMENT PRIMARY KEY,
    tabel       VARCHAR(50)  NOT NULL,
    aksi        VARCHAR(10)  NOT NULL,
    pengguna    VARCHAR(100) NOT NULL,
    waktu       TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    keterangan  TEXT         NULL
) ENGINE=InnoDB;

DROP TRIGGER IF EXISTS trg_validasi_order_item;
DROP TRIGGER IF EXISTS trg_validasi_order_status;
DROP TRIGGER IF EXISTS trg_audit_update_orders;

DELIMITER //

-- Trigger 1: Validasi harga (> 0) dan ongkos kirim (>= 0) sebelum INSERT item
CREATE TRIGGER trg_validasi_order_item
BEFORE INSERT ON order_items
FOR EACH ROW
BEGIN
    IF NEW.price <= 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Aturan bisnis ditolak: harga item (price) harus lebih besar dari 0';
    END IF;
    IF NEW.freight_value < 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Aturan bisnis ditolak: ongkos kirim (freight_value) tidak boleh negatif';
    END IF;
END //

-- Trigger 2: Validasi siklus hidup resmi order_status sebelum UPDATE orders
CREATE TRIGGER trg_validasi_order_status
BEFORE UPDATE ON orders
FOR EACH ROW
BEGIN
    IF NEW.order_status NOT IN (
        'created', 'approved', 'invoiced', 'processing',
        'shipped', 'delivered', 'canceled', 'unavailable'
    ) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Aturan bisnis ditolak: nilai order_status tidak sesuai daftar status resmi';
    END IF;
END //

-- Trigger 3: Mencatat perubahan status pesanan secara otomatis ke tabel log_audit
CREATE TRIGGER trg_audit_update_orders
AFTER UPDATE ON orders
FOR EACH ROW
BEGIN
    IF OLD.order_status <> NEW.order_status THEN
        INSERT INTO log_audit (tabel, aksi, pengguna, keterangan)
        VALUES (
            'orders',
            'UPDATE',
            CURRENT_USER(),
            CONCAT('Order ', NEW.order_id, ': ', OLD.order_status, ' -> ', NEW.order_status)
        );
    END IF;
END //

DELIMITER ;

-- ============================================================================
-- CATATAN UJI NEGATIF TRIGGER (Jalankan blok komentar di bawah SECARA TERPISAH
-- di MySQL Workbench untuk mengambil screenshot Error Code 1644):
--
-- INSERT INTO order_items (
--     order_id, order_item_id, product_id, seller_id,
--     shipping_limit_date, price, freight_value
-- )
-- SELECT order_id, 99, product_id, seller_id, NOW(), -50.00, 10.00
-- FROM order_items LIMIT 1;
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 5. TRANSAKSI ACID (K-04 Bab 2.4): Multi-Item, Multi-Metode Pembayaran,
--    dan Pembaruan Status (COMMIT & ROLLBACK)
-- ----------------------------------------------------------------------------

-- Pastikan data uji bersih terlebih dahulu agar skrip dapat diulang (idempoten)
SET SQL_SAFE_UPDATES = 0;
DELETE FROM order_payments WHERE order_id = 'test_ord_00000000000000000000001';
DELETE FROM order_items    WHERE order_id = 'test_ord_00000000000000000000001';
DELETE FROM orders         WHERE order_id = 'test_ord_00000000000000000000001';
DELETE FROM log_audit      WHERE keterangan LIKE 'Order test_ord_00000000000000000000001%';
SET SQL_SAFE_UPDATES = 1;

-- Skenario A: Transaksi berhasil (COMMIT) — 1 pesanan dengan 2 item & 2 metode bayar
START TRANSACTION;

INSERT INTO orders (
    order_id, customer_unique_id, order_status,
    order_purchase_timestamp, order_estimated_delivery_date
)
SELECT
    'test_ord_00000000000000000000001',
    customer_unique_id,
    'created',
    NOW(),
    DATE_ADD(NOW(), INTERVAL 7 DAY)
FROM customers
LIMIT 1;

-- Item ke-1 (price 120.00 + freight 15.00 = 135.00)
INSERT INTO order_items (
    order_id, order_item_id, product_id, seller_id,
    shipping_limit_date, price, freight_value
)
SELECT
    'test_ord_00000000000000000000001', 1, product_id, seller_id,
    DATE_ADD(NOW(), INTERVAL 2 DAY), 120.00, 15.00
FROM order_items
LIMIT 1;

-- Item ke-2 (price 80.00 + freight 10.00 = 90.00) -> total tagihan = 225.00
INSERT INTO order_items (
    order_id, order_item_id, product_id, seller_id,
    shipping_limit_date, price, freight_value
)
SELECT
    'test_ord_00000000000000000000001', 2, product_id, seller_id,
    DATE_ADD(NOW(), INTERVAL 2 DAY), 80.00, 10.00
FROM order_items
LIMIT 1 OFFSET 1;

-- Pembayaran ke-1 (voucher 50.00) & ke-2 (credit_card 175.00) -> total = 225.00
INSERT INTO order_payments (
    order_id, payment_sequential, payment_type, payment_installments, payment_value
) VALUES
    ('test_ord_00000000000000000000001', 1, 'voucher', 1, 50.00),
    ('test_ord_00000000000000000000001', 2, 'credit_card', 3, 175.00);

COMMIT;

-- Verifikasi Skenario A (pesanan, 2 item, 2 pembayaran, dan total tagihan 225.00)
SELECT
    o.order_id,
    o.order_status,
    fn_total_tagihan_pesanan(o.order_id) AS total_tagihan,
    (SELECT COUNT(*) FROM order_items oi WHERE oi.order_id = o.order_id) AS jumlah_item,
    (SELECT COUNT(*) FROM order_payments op WHERE op.order_id = o.order_id) AS jumlah_metode_bayar
FROM orders o
WHERE o.order_id = 'test_ord_00000000000000000000001';

-- Skenario B: Transaksi gagal / dibatalkan (ROLLBACK)
START TRANSACTION;

UPDATE orders
SET order_status = 'approved',
    order_approved_at = NOW()
WHERE order_id = 'test_ord_00000000000000000000001';

-- Pembatalan transaksi di tengah proses
ROLLBACK;

-- Verifikasi Skenario B: status harus tetap 'created' dan log_audit tidak mencatat perubahan
SELECT order_id, order_status, order_approved_at
FROM orders
WHERE order_id = 'test_ord_00000000000000000000001';

SELECT * FROM log_audit
WHERE keterangan LIKE 'Order test_ord_00000000000000000000001%';

-- Skenario C: Uji Trigger Audit dengan perubahan status sah (COMMIT)
START TRANSACTION;

UPDATE orders
SET order_status = 'approved',
    order_approved_at = NOW()
WHERE order_id = 'test_ord_00000000000000000000001';

COMMIT;

-- Verifikasi Skenario C: baris audit otomatis masuk ke tabel log_audit
SELECT * FROM log_audit
WHERE keterangan LIKE 'Order test_ord_00000000000000000000001%'
ORDER BY id DESC;

-- Pembersihan akhir data uji agar jumlah baris tabel utama kembali murni dataset asli
SET SQL_SAFE_UPDATES = 0;
DELETE FROM order_payments WHERE order_id = 'test_ord_00000000000000000000001';
DELETE FROM order_items    WHERE order_id = 'test_ord_00000000000000000000001';
DELETE FROM orders         WHERE order_id = 'test_ord_00000000000000000000001';
DELETE FROM log_audit      WHERE keterangan LIKE 'Order test_ord_00000000000000000000001%';
SET SQL_SAFE_UPDATES = 1;
