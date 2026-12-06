-- ============================================================================
-- FILE: 8_keamanan_basis_data.sql
-- BAB IV (4.1): KEAMANAN BASIS DATA (DATABASE SECURITY) - LANGKAH 1 s.d. 6
-- DATABASE: olist_db (Skema 3NF 9 Tabel + Objek Bab 3.5)
-- DBMS: MySQL 8.0 (InnoDB, utf8mb4)
-- Catatan:
--   1. Jalankan file ini sebagai akun 'root'.
--   2. Skrip ini bersifat idempoten (aman dijalankan ulang tanpa galat).
--   3. Setiap user dibuat untuk host 'localhost' DAN '%' agar bisa login baik
--      lewat 127.0.0.1, localhost, maupun Docker.
--   4. Blok UJI OTORISASI di bagian paling bawah sengaja dikomentari (--):
--      jalankan manual hanya setelah login sebagai user_staf1 / user_manajer1.
-- ============================================================================

USE olist_db;

-- ============================================================================
-- LANGKAH 1 & 2: PEMETAAN ROLE, USER, DAN PRINSIP LEAST PRIVILEGE
-- ============================================================================
-- Pemetaan Aktor -> Role:
--   1. role_admin_db         : Administrator / DBA (kontrol penuh olist_db)
--   2. role_staf_operasional : Staf Operasional & CS (kelola transaksi harian,
--                              tanpa hak DELETE & tanpa akses stg_*/log_audit)
--   3. role_manajer_analis   : Manajer / Analis Bisnis (hanya akses VIEW teragregasi
--                              dan Stored Procedure/Function laporan, melindungi
--                              identitas & lokasi rinci pelanggan / K-06)

-- 1. Bersihkan user dan role lama agar skrip dapat diulang (idempoten)
DROP USER IF EXISTS
    'user_admin1'@'localhost',   'user_admin1'@'%',
    'user_staf1'@'localhost',    'user_staf1'@'%',
    'user_manajer1'@'localhost', 'user_manajer1'@'%';

DROP ROLE IF EXISTS
    'role_admin_db',
    'role_staf_operasional',
    'role_manajer_analis';

-- 2. Buat Role
CREATE ROLE
    'role_admin_db',
    'role_staf_operasional',
    'role_manajer_analis';

-- 3. Berikan Hak Akses Minimum (Least Privilege) ke Masing-Masing Role

-- A. Role Admin / DBA: akses penuh pada database olist_db
GRANT ALL PRIVILEGES ON olist_db.* TO 'role_admin_db';

-- B. Role Staf Operasional:
--    - Hanya baca (SELECT) pada tabel referensi/master
--    - Kelola data transaksi (SELECT, INSERT, UPDATE) tanpa hak DELETE
--    - Tidak diberi akses ke tabel staging (stg_*) maupun tabel log_audit
GRANT SELECT ON olist_db.geolocation        TO 'role_staf_operasional';
GRANT SELECT ON olist_db.product_categories TO 'role_staf_operasional';
GRANT SELECT ON olist_db.products           TO 'role_staf_operasional';
GRANT SELECT ON olist_db.sellers            TO 'role_staf_operasional';
GRANT SELECT ON olist_db.customers          TO 'role_staf_operasional';

GRANT SELECT, INSERT, UPDATE ON olist_db.orders         TO 'role_staf_operasional';
GRANT SELECT, INSERT, UPDATE ON olist_db.order_items    TO 'role_staf_operasional';
GRANT SELECT, INSERT, UPDATE ON olist_db.order_payments TO 'role_staf_operasional';
GRANT SELECT, INSERT, UPDATE ON olist_db.order_reviews  TO 'role_staf_operasional';

GRANT EXECUTE ON FUNCTION olist_db.fn_total_tagihan_pesanan TO 'role_staf_operasional';

-- C. Role Manajer / Analis Bisnis:
--    - Hanya boleh membaca VIEW teragregasi & menjalankan SP/Function laporan
--    - Tidak memiliki akses ke tabel mentah customers/orders (privasi K-06)
GRANT SELECT ON olist_db.v_ringkasan_penjualan TO 'role_manajer_analis';
GRANT SELECT ON olist_db.v_kinerja_penjual     TO 'role_manajer_analis';
GRANT EXECUTE ON PROCEDURE olist_db.sp_laporan_penjualan_periode TO 'role_manajer_analis';
GRANT EXECUTE ON FUNCTION  olist_db.fn_total_tagihan_pesanan     TO 'role_manajer_analis';

-- 4. Buat Akun User MySQL (untuk 'localhost' dan '%' agar anti gagal resolve)
CREATE USER 'user_admin1'@'localhost'   IDENTIFIED BY 'AdminOlist#2026!';
CREATE USER 'user_admin1'@'%'           IDENTIFIED BY 'AdminOlist#2026!';

CREATE USER 'user_staf1'@'localhost'    IDENTIFIED BY 'StafOlist#2026!';
CREATE USER 'user_staf1'@'%'            IDENTIFIED BY 'StafOlist#2026!';

CREATE USER 'user_manajer1'@'localhost' IDENTIFIED BY 'ManajerOlist#2026!';
CREATE USER 'user_manajer1'@'%'         IDENTIFIED BY 'ManajerOlist#2026!';

-- 5. Pasangkan Role ke User dan Aktifkan sebagai Default Role saat Login
GRANT 'role_admin_db'         TO 'user_admin1'@'localhost',   'user_admin1'@'%';
GRANT 'role_staf_operasional' TO 'user_staf1'@'localhost',    'user_staf1'@'%';
GRANT 'role_manajer_analis'   TO 'user_manajer1'@'localhost', 'user_manajer1'@'%';

SET DEFAULT ROLE 'role_admin_db'         TO 'user_admin1'@'localhost',   'user_admin1'@'%';
SET DEFAULT ROLE 'role_staf_operasional' TO 'user_staf1'@'localhost',    'user_staf1'@'%';
SET DEFAULT ROLE 'role_manajer_analis'   TO 'user_manajer1'@'localhost', 'user_manajer1'@'%';

FLUSH PRIVILEGES;

-- 6. Verifikasi User, Role, dan Hak Akses (Screenshot untuk Bukti Laporan 4.1)
SELECT user, host, plugin, account_locked
FROM mysql.user
WHERE user LIKE 'user\_%' OR user LIKE 'role\_%'
ORDER BY user, host;

SHOW GRANTS FOR 'user_admin1'@'localhost'   USING 'role_admin_db';
SHOW GRANTS FOR 'user_staf1'@'localhost'    USING 'role_staf_operasional';
SHOW GRANTS FOR 'user_manajer1'@'localhost' USING 'role_manajer_analis';

-- ============================================================================
-- LANGKAH 3: AUTENTIKASI & HASH KATA SANDI PENGGUNA APLIKASI (SHA-256 + SALT)
-- ============================================================================
-- Membuat 1 tabel baru (app_users) untuk akun pengelola aplikasi e-commerce.
-- Kata sandi tidak disimpan sebagai plaintext, melainkan SHA2(salt + password, 256).

DROP TABLE IF EXISTS app_users;

CREATE TABLE app_users (
    user_id        INT AUTO_INCREMENT PRIMARY KEY,
    username       VARCHAR(50) NOT NULL UNIQUE,
    password_salt  CHAR(32)    NOT NULL,
    password_hash  CHAR(64)    NOT NULL,
    role_pengguna  ENUM('admin_db', 'staf_operasional', 'manajer_analis') NOT NULL,
    is_active      TINYINT(1)  NOT NULL DEFAULT 1,
    created_at     TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

SET @salt_admin   = REPLACE(UUID(), '-', '');
SET @salt_staf    = REPLACE(UUID(), '-', '');
SET @salt_manajer = REPLACE(UUID(), '-', '');

INSERT INTO app_users (username, password_salt, password_hash, role_pengguna) VALUES
    ('admin_olist',   @salt_admin,   SHA2(CONCAT(@salt_admin,   'AdminApp#2026!'),   256), 'admin_db'),
    ('staf_olist',    @salt_staf,    SHA2(CONCAT(@salt_staf,    'StafApp#2026!'),    256), 'staf_operasional'),
    ('manajer_olist', @salt_manajer, SHA2(CONCAT(@salt_manajer, 'ManajerApp#2026!'), 256), 'manajer_analis');

-- Bukti 3a: Isi tabel app_users (kata sandi tersimpan dalam bentuk salt + hash acak)
SELECT user_id, username, role_pengguna, password_salt, password_hash
FROM app_users;

-- Bukti 3b: Simulasi verifikasi login (sandi benar vs sandi salah)
SELECT
    username,
    role_pengguna,
    CASE
        WHEN password_hash = SHA2(CONCAT(password_salt, 'StafApp#2026!'), 256) THEN 'LOGIN BERHASIL'
        ELSE 'LOGIN DITOLAK'
    END AS uji_sandi_benar,
    CASE
        WHEN password_hash = SHA2(CONCAT(password_salt, 'SandiSalah123'), 256) THEN 'LOGIN BERHASIL'
        ELSE 'LOGIN DITOLAK'
    END AS uji_sandi_salah
FROM app_users
WHERE username = 'staf_olist';

-- ============================================================================
-- LANGKAH 4: ENKRIPSI KONEKSI (SSL/TLS) & ENKRIPSI KOLOM SENSITIF (AES)
-- ============================================================================

-- 4A. Verifikasi Enkripsi Data in Transit (SSL/TLS pada MySQL Server & Koneksi)
SHOW VARIABLES WHERE Variable_name IN ('have_ssl', 'ssl_cert', 'ssl_key', 'require_secure_transport');
SHOW STATUS WHERE Variable_name IN ('Ssl_cipher', 'Ssl_version');

-- 4B. Enkripsi Data at Rest pada Kolom Sensitif Lokasi Pelanggan (customers)
-- Menambah kolom zip_code_enc secara idempoten tanpa mengubah jumlah baris 96.096
DROP PROCEDURE IF EXISTS sp_tambah_kolom_enkripsi;
DELIMITER //
CREATE PROCEDURE sp_tambah_kolom_enkripsi()
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.COLUMNS
        WHERE TABLE_SCHEMA = 'olist_db'
          AND TABLE_NAME = 'customers'
          AND COLUMN_NAME = 'zip_code_enc'
    ) THEN
        ALTER TABLE customers
            ADD COLUMN zip_code_enc VARBINARY(128) NULL AFTER customer_zip_code_prefix;
    END IF;
END //
DELIMITER ;

CALL sp_tambah_kolom_enkripsi();
DROP PROCEDURE IF EXISTS sp_tambah_kolom_enkripsi;

-- Mengenkripsi seluruh data kode pos pelanggan asli menggunakan AES_ENCRYPT
SET @aes_kunci = 'KunciRahasiaOlist#2026!';
SET SQL_SAFE_UPDATES = 0;
UPDATE customers
SET zip_code_enc = AES_ENCRYPT(CAST(customer_zip_code_prefix AS CHAR(10)), @aes_kunci);
SET SQL_SAFE_UPDATES = 1;

-- Bukti 4: Bandingkan data terenkripsi (HEX) vs dekripsi kunci benar & kunci salah
SELECT
    customer_unique_id,
    customer_zip_code_prefix                                   AS kode_pos_asli,
    HEX(zip_code_enc)                                          AS kode_pos_terenkripsi_hex,
    CAST(AES_DECRYPT(zip_code_enc, @aes_kunci) AS CHAR)        AS dekripsi_kunci_benar,
    CAST(AES_DECRYPT(zip_code_enc, 'KunciSalah') AS CHAR)      AS dekripsi_kunci_salah
FROM customers
LIMIT 5;

-- ============================================================================
-- LANGKAH 5: PENCEGAHAN SQL INJECTION DENGAN PREPARED STATEMENT
-- ============================================================================

-- 5A. Demo Query RENTAN (Sebelum diperbaiki):
--     Input berbahaya digabung langsung ke string SQL sehingga membocorkan
--     seluruh akun di tabel app_users.
SET @input_username = ''' OR ''1''=''1';
SET @query_rentan = CONCAT(
    'SELECT user_id, username, role_pengguna FROM app_users WHERE username = ''',
    @input_username,
    ''''
);

SELECT @query_rentan AS query_rentan_terbentuk;

PREPARE stmt_rentan FROM @query_rentan;
EXECUTE stmt_rentan; 
DEALLOCATE PREPARE stmt_rentan;

-- 5B. Perbaikan dengan PREPARED STATEMENT (Sesudah diperbaiki):
--     Payload injeksi dianggap teks biasa -> 0 baris bocor.
PREPARE stmt_aman FROM
    'SELECT user_id, username, role_pengguna FROM app_users WHERE username = ?';
EXECUTE stmt_aman USING @input_username; 
DEALLOCATE PREPARE stmt_aman;

-- 5C. Uji Prepared Statement dengan input sah (harus tetap mengembalikan 1 baris)
SET @input_sah = 'staf_olist';
PREPARE stmt_aman_valid FROM
    'SELECT user_id, username, role_pengguna FROM app_users WHERE username = ?';
EXECUTE stmt_aman_valid USING @input_sah;
DEALLOCATE PREPARE stmt_aman_valid;

-- ============================================================================
-- LANGKAH 6: AUDIT DAN LOGGING PERUBAHAN DATA PENTING (LOG_AUDIT & TRIGGER)
-- ============================================================================
-- Memakai tabel log_audit & trigger trg_audit_update_orders dari file 7,
-- serta menambah trigger audit untuk DELETE orders & UPDATE order_payments.

CREATE TABLE IF NOT EXISTS log_audit (
    id          INT AUTO_INCREMENT PRIMARY KEY,
    tabel       VARCHAR(50)  NOT NULL,
    aksi        VARCHAR(10)  NOT NULL,
    pengguna    VARCHAR(100) NOT NULL,
    waktu       TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    keterangan  TEXT         NULL
) ENGINE=InnoDB;

DROP TRIGGER IF EXISTS trg_audit_delete_orders;
DROP TRIGGER IF EXISTS trg_audit_update_payments;

DELIMITER //

-- Trigger Audit 2: Mencatat setiap penghapusan baris pada orders
CREATE TRIGGER trg_audit_delete_orders
AFTER DELETE ON orders
FOR EACH ROW
BEGIN
    INSERT INTO log_audit (tabel, aksi, pengguna, keterangan)
    VALUES (
        'orders',
        'DELETE',
        CURRENT_USER(),
        CONCAT('Order ', OLD.order_id, ' (status: ', OLD.order_status, ') dihapus')
    );
END //

-- Trigger Audit 3: Mencatat perubahan nominal atau metode pembayaran
CREATE TRIGGER trg_audit_update_payments
AFTER UPDATE ON order_payments
FOR EACH ROW
BEGIN
    IF OLD.payment_value <> NEW.payment_value OR OLD.payment_type <> NEW.payment_type THEN
        INSERT INTO log_audit (tabel, aksi, pengguna, keterangan)
        VALUES (
            'order_payments',
            'UPDATE',
            CURRENT_USER(),
            CONCAT(
                'Order ', NEW.order_id, ' seq ', NEW.payment_sequential,
                ': ', OLD.payment_type, '(', OLD.payment_value, ') -> ',
                NEW.payment_type, '(', NEW.payment_value, ')'
            )
        );
    END IF;
END //

DELIMITER ;

-- Uji Trigger Audit menggunakan 1 transaksi uji (lalu dihapus lagi sehingga
-- jumlah baris asli orders & order_payments tetap utuh, sementara jejaknya
-- tersimpan di log_audit)
SET SQL_SAFE_UPDATES = 0;
DELETE FROM log_audit WHERE keterangan LIKE '%sec_audit_ord_000000000000000001%';
DELETE FROM orders    WHERE order_id = 'sec_audit_ord_000000000000000001';
SET SQL_SAFE_UPDATES = 1;

INSERT INTO orders (
    order_id, customer_unique_id, order_status,
    order_purchase_timestamp, order_estimated_delivery_date
)
SELECT
    'sec_audit_ord_000000000000000001',
    customer_unique_id,
    'created',
    NOW(),
    DATE_ADD(NOW(), INTERVAL 7 DAY)
FROM customers
LIMIT 1;

INSERT INTO order_payments (
    order_id, payment_sequential, payment_type, payment_installments, payment_value
) VALUES (
    'sec_audit_ord_000000000000000001', 1, 'voucher', 1, 150.00
);

-- 1. Pemicu trg_audit_update_orders (perubahan status pesanan)
UPDATE orders
SET order_status = 'approved',
    order_approved_at = NOW()
WHERE order_id = 'sec_audit_ord_000000000000000001';

-- 2. Pemicu trg_audit_update_payments (perubahan nominal pembayaran)
UPDATE order_payments
SET payment_value = 200.00
WHERE order_id = 'sec_audit_ord_000000000000000001'
  AND payment_sequential = 1;

-- 3. Pemicu trg_audit_delete_orders (menghapus order uji sekaligus membersihkan
--    data uji order_payments melalui ON DELETE CASCADE)
DELETE FROM orders
WHERE order_id = 'sec_audit_ord_000000000000000001';

-- Bukti 6: Tampilkan daftar trigger & isi tabel log_audit (Screenshot Laporan)
SHOW TRIGGERS FROM olist_db;
SELECT id, tabel, aksi, pengguna, waktu, keterangan
FROM log_audit
ORDER BY id DESC
LIMIT 10;

-- ============================================================================
-- PANDUAN UJI OTORISASI (JANGAN DI-RUN SEBAGAI ROOT!)
-- Salin dan jalankan perintah di bawah ini di terminal CMD setelah login
-- menggunakan akun user_staf1 / user_manajer1:
--
-- Login CMD (MySQL lokal 8.0.43):
--   "C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe" -h 127.0.0.1 -P 3306 -u user_staf1 -p"StafOlist#2026!" olist_db
--   "C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe" -h 127.0.0.1 -P 3306 -u user_manajer1 -p"ManajerOlist#2026!" olist_db
--
-- [UJI A] Setelah login sebagai user_staf1:
-- SELECT CURRENT_USER(), CURRENT_ROLE();
-- SELECT order_id, order_status FROM olist_db.orders LIMIT 5;
-- DELETE FROM olist_db.orders WHERE order_id = 'test_tidak_ada';
-- SELECT * FROM olist_db.log_audit LIMIT 5;
-- SELECT * FROM olist_db.stg_orders LIMIT 5;
--
-- [UJI B] Setelah login sebagai user_manajer1:
-- SELECT CURRENT_USER(), CURRENT_ROLE();
-- SELECT * FROM olist_db.v_ringkasan_penjualan LIMIT 5;
-- CALL olist_db.sp_laporan_penjualan_periode('2018-01-01 00:00:00', '2018-03-31 23:59:59');
-- SELECT * FROM olist_db.customers LIMIT 5;
-- SELECT * FROM olist_db.orders LIMIT 5;
-- ============================================================================


SHOW VARIABLES WHERE Variable_name IN ('log_bin', 'binlog_format', 'datadir', 'gtid_mode');
SHOW BINARY LOGS;