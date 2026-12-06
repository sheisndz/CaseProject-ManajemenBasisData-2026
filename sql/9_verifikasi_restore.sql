-- ============================================================================
-- FILE: 9_verifikasi_restore.sql
-- BAB IV (4.2): VERIFIKASI HASIL RESTORE (olist_db vs olist_db_restore)
-- DBMS: MySQL 8.0
-- Catatan: Bandingkan jumlah baris seluruh tabel serta kelengkapan View,
--          Function, Stored Procedure, dan Trigger setelah proses restore.
-- ============================================================================

-- 1. Perbandingan jumlah baris seluruh tabel (Asli vs Restore)
SELECT 'geolocation' AS nama_tabel,
       (SELECT COUNT(*) FROM olist_db.geolocation)         AS baris_asli,
       (SELECT COUNT(*) FROM olist_db_restore.geolocation) AS baris_restore,
       CAST((SELECT COUNT(*) FROM olist_db_restore.geolocation) AS SIGNED) -
       CAST((SELECT COUNT(*) FROM olist_db.geolocation) AS SIGNED) AS selisih
UNION ALL
SELECT 'product_categories',
       (SELECT COUNT(*) FROM olist_db.product_categories),
       (SELECT COUNT(*) FROM olist_db_restore.product_categories),
       CAST((SELECT COUNT(*) FROM olist_db_restore.product_categories) AS SIGNED) -
       CAST((SELECT COUNT(*) FROM olist_db.product_categories) AS SIGNED)
UNION ALL
SELECT 'customers',
       (SELECT COUNT(*) FROM olist_db.customers),
       (SELECT COUNT(*) FROM olist_db_restore.customers),
       CAST((SELECT COUNT(*) FROM olist_db_restore.customers) AS SIGNED) -
       CAST((SELECT COUNT(*) FROM olist_db.customers) AS SIGNED)
UNION ALL
SELECT 'sellers',
       (SELECT COUNT(*) FROM olist_db.sellers),
       (SELECT COUNT(*) FROM olist_db_restore.sellers),
       CAST((SELECT COUNT(*) FROM olist_db_restore.sellers) AS SIGNED) -
       CAST((SELECT COUNT(*) FROM olist_db.sellers) AS SIGNED)
UNION ALL
SELECT 'products',
       (SELECT COUNT(*) FROM olist_db.products),
       (SELECT COUNT(*) FROM olist_db_restore.products),
       CAST((SELECT COUNT(*) FROM olist_db_restore.products) AS SIGNED) -
       CAST((SELECT COUNT(*) FROM olist_db.products) AS SIGNED)
UNION ALL
SELECT 'orders',
       (SELECT COUNT(*) FROM olist_db.orders),
       (SELECT COUNT(*) FROM olist_db_restore.orders),
       CAST((SELECT COUNT(*) FROM olist_db_restore.orders) AS SIGNED) -
       CAST((SELECT COUNT(*) FROM olist_db.orders) AS SIGNED)
UNION ALL
SELECT 'order_items',
       (SELECT COUNT(*) FROM olist_db.order_items),
       (SELECT COUNT(*) FROM olist_db_restore.order_items),
       CAST((SELECT COUNT(*) FROM olist_db_restore.order_items) AS SIGNED) -
       CAST((SELECT COUNT(*) FROM olist_db.order_items) AS SIGNED)
UNION ALL
SELECT 'order_payments',
       (SELECT COUNT(*) FROM olist_db.order_payments),
       (SELECT COUNT(*) FROM olist_db_restore.order_payments),
       CAST((SELECT COUNT(*) FROM olist_db_restore.order_payments) AS SIGNED) -
       CAST((SELECT COUNT(*) FROM olist_db.order_payments) AS SIGNED)
UNION ALL
SELECT 'order_reviews',
       (SELECT COUNT(*) FROM olist_db.order_reviews),
       (SELECT COUNT(*) FROM olist_db_restore.order_reviews),
       CAST((SELECT COUNT(*) FROM olist_db_restore.order_reviews) AS SIGNED) -
       CAST((SELECT COUNT(*) FROM olist_db.order_reviews) AS SIGNED)
UNION ALL
SELECT 'app_users',
       (SELECT COUNT(*) FROM olist_db.app_users),
       (SELECT COUNT(*) FROM olist_db_restore.app_users),
       CAST((SELECT COUNT(*) FROM olist_db_restore.app_users) AS SIGNED) -
       CAST((SELECT COUNT(*) FROM olist_db.app_users) AS SIGNED)
UNION ALL
SELECT 'log_audit',
       (SELECT COUNT(*) FROM olist_db.log_audit),
       (SELECT COUNT(*) FROM olist_db_restore.log_audit),
       CAST((SELECT COUNT(*) FROM olist_db_restore.log_audit) AS SIGNED) -
       CAST((SELECT COUNT(*) FROM olist_db.log_audit) AS SIGNED);

-- 2. Verifikasi objek lanjutan ikut terpulihkan di olist_db_restore
SELECT 'VIEW' AS tipe_objek, TABLE_NAME AS nama_objek
FROM information_schema.VIEWS
WHERE TABLE_SCHEMA = 'olist_db_restore'
UNION ALL
SELECT ROUTINE_TYPE, ROUTINE_NAME
FROM information_schema.ROUTINES
WHERE ROUTINE_SCHEMA = 'olist_db_restore'
UNION ALL
SELECT 'TRIGGER', TRIGGER_NAME
FROM information_schema.TRIGGERS
WHERE TRIGGER_SCHEMA = 'olist_db_restore'
ORDER BY tipe_objek, nama_objek;
