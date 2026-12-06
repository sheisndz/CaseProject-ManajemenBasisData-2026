-- Active: 1775381181587@@127.0.0.1@3306@olist_db
-- =====================================================================
-- 12_monitoring.sql
-- Pemantauan basis data MySQL 8 (bagian 4.5), basis data olist_db
--
-- Cara menjalankan (PowerShell, dari folder CaseProject):
--   Get-Content sql\12_monitoring.sql | docker exec -i mysql-source mysql -uroot -prootpassword123 -t 2>$null
-- Opsi -t membuat hasil tampil dalam bentuk tabel agar enak di-screenshot.
-- =====================================================================

USE olist_db;

-- ---------------------------------------------------------------------
-- 1. Konfigurasi pemantauan (bukti pengaktifan, Gambar 1)
-- ---------------------------------------------------------------------
SHOW VARIABLES WHERE Variable_name IN
  ('slow_query_log', 'long_query_time', 'log_output',
   'performance_schema', 'event_scheduler');

-- ---------------------------------------------------------------------
-- 2. Pemantauan harian: sesi, koneksi, dan kapasitas (Gambar 4)
-- ---------------------------------------------------------------------
-- Query yang sedang berjalan saat ini (foto sesaat)
SHOW FULL PROCESSLIST;

-- Jumlah koneksi dan thread aktif

SHOW STATUS LIKE 'Threads_connected';
SHOW STATUS LIKE 'Threads_running';

-- Kapasitas koneksi
SHOW VARIABLES LIKE 'max_connections';

-- Rasio koneksi terhadap kapasitas (ambang: 80%)
SELECT s.VARIABLE_VALUE AS koneksi_aktif,
       v.VARIABLE_VALUE AS max_koneksi,
       ROUND(s.VARIABLE_VALUE / v.VARIABLE_VALUE * 100, 1) AS persen_terpakai
FROM performance_schema.global_status s
CROSS JOIN performance_schema.global_variables v
WHERE s.VARIABLE_NAME = 'Threads_connected'
  AND v.VARIABLE_NAME = 'max_connections';

-- ---------------------------------------------------------------------
-- 3. Slow query (Gambar 2)
-- ---------------------------------------------------------------------
-- Rekap per jenis query
SELECT sql_text,
       COUNT(*)        AS jumlah,
       MIN(query_time) AS tercepat,
       MAX(query_time) AS terlama
FROM mysql.slow_log
GROUP BY sql_text;

-- 8 catatan terbaru
SELECT start_time, query_time, LEFT(sql_text, 40) AS sql_text
FROM mysql.slow_log
ORDER BY start_time DESC
LIMIT 8;

-- ---------------------------------------------------------------------
-- 4. Performance schema: query yang paling banyak menyita waktu
--    (AVG_TIMER_WAIT dalam pikodetik, dibagi 1e9 menjadi milidetik)
-- ---------------------------------------------------------------------
SELECT LEFT(DIGEST_TEXT, 40) AS query,
       COUNT_STAR            AS jumlah,
       ROUND(AVG_TIMER_WAIT / 1000000000, 1) AS rata_ms
FROM performance_schema.events_statements_summary_by_digest
ORDER BY SUM_TIMER_WAIT DESC
LIMIT 5;

-- ---------------------------------------------------------------------
-- 5. Lock dan deadlock
-- ---------------------------------------------------------------------
-- Transaksi yang sedang menunggu lock (kosong = tidak ada yang menunggu)
SELECT * FROM performance_schema.data_lock_waits LIMIT 10;

-- Laporan internal InnoDB (lihat bagian LATEST DETECTED DEADLOCK)
SHOW ENGINE INNODB STATUS;

-- ---------------------------------------------------------------------
-- 6. Status replikasi
--    Dijalankan di REPLICA, bukan di source:
--    docker exec mysql-replica mysql -uroot -prootpassword123 -e "SHOW REPLICA STATUS\G"
--    Periksa Replica_IO_Running dan Replica_SQL_Running (harus Yes).
-- ---------------------------------------------------------------------


