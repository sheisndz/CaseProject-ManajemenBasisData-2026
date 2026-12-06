-- ============================================================================
-- FILE: 11b_replikasi_panduan.sql
-- BAB IV (4.4B): REFERENSI PERINTAH SQL REPLIKASI SOURCE-REPLICA (MYSQL 8.0)
-- Catatan: File ini merupakan dokumentasi perintah SQL yang dijalankan oleh
--          scripts/setup_dan_uji_replikasi.ps1 pada kontainer mysql-source
--          (port 3307) dan mysql-replica (port 3308).
-- ============================================================================

-- [1] DI INSTANCE SOURCE (mysql-source, server-id = 1):
CREATE USER IF NOT EXISTS 'repl'@'%' IDENTIFIED BY 'ReplOlist#2026!';
GRANT REPLICATION SLAVE ON *.* TO 'repl'@'%';
FLUSH PRIVILEGES;
SHOW MASTER STATUS;

-- [2] DI INSTANCE REPLICA (mysql-replica, server-id = 2):
STOP REPLICA;
CHANGE REPLICATION SOURCE TO
    SOURCE_HOST = 'mysql-source',
    SOURCE_USER = 'repl',
    SOURCE_PASSWORD = 'ReplOlist#2026!',
    SOURCE_AUTO_POSITION = 1,
    GET_SOURCE_PUBLIC_KEY = 1;
START REPLICA;
SHOW REPLICA STATUS\G

-- [3] UJI SINKRONISASI (Di Source: INSERT -> UPDATE -> DELETE pada olist_db.orders)
-- [4] UJI PROTEKSI REPLICA (Di Replica):
SET GLOBAL super_read_only = ON;
-- Percobaan INSERT langsung di replica akan ditolak dengan Error 1290

-- [5] UJI PEMBAGIAN BEBAN BACA (Di Replica):
SELECT * FROM olist_db.v_ringkasan_penjualan LIMIT 5;

-- [6] FAILOVER MANUAL (Promosi Replica menjadi Source baru):
STOP REPLICA;
RESET REPLICA ALL;
SET GLOBAL super_read_only = OFF;
SET GLOBAL read_only = OFF;

