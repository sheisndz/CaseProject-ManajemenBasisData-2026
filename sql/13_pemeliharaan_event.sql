-- =====================================================================
-- 13_pemeliharaan_event.sql
-- Pemeliharaan rutin terjadwal MySQL 8 (bagian 4.5), basis data olist_db
--
-- Cara menjalankan (PowerShell, dari folder CaseProject):
--   Get-Content sql\13_pemeliharaan_event.sql | docker exec -i mysql-source mysql -uroot -prootpassword123 -t 2>$null
--
-- Syarat: event_scheduler = ON (sudah diatur di docker-compose.yml).
-- Pastikan tabel `orders` ada di DDL.sql; ganti namanya bila berbeda.
-- =====================================================================

USE olist_db;

-- Tabel pencatat kegiatan pemeliharaan (juga dipakai sebagai catatan insiden)
CREATE TABLE IF NOT EXISTS log_pemeliharaan (
  id    INT AUTO_INCREMENT PRIMARY KEY,
  tugas VARCHAR(100),
  waktu DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- Mingguan: memperbarui statistik tabel agar MySQL memilih rencana query efisien
CREATE EVENT IF NOT EXISTS ev_analyze_mingguan
  ON SCHEDULE EVERY 1 WEEK
  DO ANALYZE TABLE orders;

-- Bulanan: menghapus catatan pemeliharaan yang lebih tua dari 12 bulan
CREATE EVENT IF NOT EXISTS ev_hapus_log_lama
  ON SCHEDULE EVERY 1 MONTH
  DO DELETE FROM log_pemeliharaan WHERE waktu < NOW() - INTERVAL 12 MONTH;

-- Bukti: daftar event terjadwal (Gambar 7)
SHOW EVENTS;

-- ---------------------------------------------------------------------
-- Dijalankan manual (bulanan), tidak dijadwalkan lewat event karena
-- OPTIMIZE mengunci tabel dan sebaiknya dilakukan di jam sepi:
-- ---------------------------------------------------------------------
-- OPTIMIZE TABLE orders;
