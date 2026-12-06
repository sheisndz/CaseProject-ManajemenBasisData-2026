# Case Project Manajemen Basis Data — Olist E-Commerce (`olist_db`)

Implementasi lengkap basis data relasional **Olist E-Commerce** pada **MySQL 8.0** menggunakan **Docker Compose**, mencakup:
- Perancangan skema 3NF, staging, impor CSV, pembersihan data, dan rekonsiliasi.
- Query analitik, View, Stored Procedure, Trigger, dan Transaksi.
- Keamanan basis data (RBAC / *Least Privilege*), Backup & Restore, Optimasi Kinerja, Partisi & Kapasitas, serta Replikasi **Source–Replica (GTID)**.
- Pemantauan & Alerting otomatis menggunakan **mysqld_exporter → Prometheus → Grafana (Provisioned)** serta pemeliharaan terjadwal dengan **MySQL Event Scheduler**.

---

## Prasyarat

Pastikan perangkat sudah terpasang:
1. **Docker Desktop** (Engine aktif) dan **Docker Compose**
2. **Git**
3. **PowerShell** (Windows) — untuk menjalankan skrip `.ps1`
4. *(Opsional)* **Python 3** (`matplotlib`) — hanya jika ingin menjalankan ulang `scripts/plot_proyeksi_4_4.py`

---

## Struktur Proyek

```text
CaseProject/
├── docker-compose.yml              # Stack: mysql-source, mysql-replica, 2x exporter, prometheus, grafana
├── .env.example                    # Contoh variabel lingkungan (password MySQL & Grafana)
├── dataset/                        # Dataset CSV Olist (siap impor)
├── sql/
│   ├── DDL.sql                     # Skema 3NF (9 tabel olist_db)
│   ├── 1-Staging.sql               # Tabel staging
│   ├── 2-Impor.sql                 # Impor CSV ke staging
│   ├── 3-Cleaning.sql              # Pembersihan data
│   ├── 4-Pengisian ke tabel asli.sql
│   ├── 5-Rekonsiliasi.sql          # Validasi jumlah baris & integritas
│   ├── 6_query_informasi.sql       # Query laporan bisnis
│   ├── 7_view_proc_trigger_tx.sql  # View, Stored Procedure, Trigger, Transaksi
│   ├── 8_keamanan_basis_data.sql   # Role & User (RBAC)
│   ├── 9_verifikasi_restore.sql    # Verifikasi hasil restore
│   ├── 10_optimasi_kinerja.sql     # Indexing & optimasi query
│   ├── 11_kapasitas_partisi.sql    # Analisis kapasitas & partisi
│   ├── 11b_replikasi_panduan.sql   # Panduan SQL replikasi GTID
│   ├── 12_monitoring.sql           # Query pemantauan harian, slow log, lock
│   └── 13_pemeliharaan_event.sql   # Event Scheduler pemeliharaan rutin
├── monitoring/
│   ├── exporter/                   # Konfigurasi koneksi mysqld_exporter (source & replica)
│   ├── prometheus/                 # prometheus.yml & rules.yml (4 alert rules)
│   └── grafana/                    # Provisioning otomatis: datasource, dashboard, & alerting
├── scripts/                        # Skrip PowerShell (backup, pemulihan, replikasi, uji beban)
└── backups/                        # Direktori output backup lokal (*.sql diabaikan Git)
```

---

## Panduan Menjalankan di Perangkat Baru

### 1. Clone Repository & Siapkan `.env`

```powershell
git clone https://github.com/sheisndz/CaseProject-ManajemenBasisData-2026.git
cd CaseProject-ManajemenBasisData-2026
Copy-Item .env.example .env
```

*(Opsional)* Ubah nilai `MYSQL_ROOT_PASSWORD`, `GF_SECURITY_ADMIN_USER`, dan `GF_SECURITY_ADMIN_PASSWORD` di `.env` sesuai kebutuhan (default: `rootpassword123` untuk MySQL, `admin`/`admin` untuk Grafana).

---

### 2. Jalankan Seluruh Layanan Docker

Pastikan **Docker Desktop** sudah berjalan, lalu jalankan:

```powershell
docker compose up -d
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
```

Tunggu sekitar 20–30 detik hingga keenam container berstatus `Up`:

| Container | Port Host | Fungsi |
| :--- | :---: | :--- |
| `mysql-source` | `3307` | Server MySQL 8.0 utama (read/write, slow log, event scheduler) |
| `mysql-replica` | `3308` | Server MySQL 8.0 replika (`read_only=ON`) |
| `exporter-source` | `9104` | Metrik MySQL Source untuk Prometheus |
| `exporter-replica` | `9105` | Metrik MySQL Replica untuk Prometheus |
| `prometheus` | `9090` | Penyimpanan metrik & evaluasi alert (`rules.yml`) |
| `grafana` | `3000` | Dashboard **MySQL Olist Monitoring** & Grafana Alerting |

---

### 3. Inisialisasi Basis Data (`olist_db`)

> **Catatan Path Dataset (`sql/2-Impor.sql`):**
> Skrip `sql/2-Impor.sql` sudah diarahkan ke `/var/lib/mysql-files/dataset/` (sesuai volume mount `./dataset` pada `docker-compose.yml`), sehingga dapat langsung dijalankan lewat Docker (`docker exec`) di perangkat mana pun tanpa mengubah path.
> Jika Anda menjalankan `sql/2-Impor.sql` dari aplikasi GUI lokal (DBeaver / MySQL Workbench), ganti `/var/lib/mysql-files/dataset/` menjadi path absolut folder `dataset/` di komputer Anda (gunakan garis miring `/`, misalnya `C:/Users/<nama>/CaseProject/dataset/`).

Jalankan skrip SQL secara berurutan pada `mysql-source`:

```powershell
# 1. Buat skema tabel 3NF
Get-Content sql\DDL.sql | docker exec -i mysql-source mysql -uroot -prootpassword123

# 2. Staging, impor CSV, cleaning, pengisian tabel utama, dan rekonsiliasi
Get-Content sql\1-Staging.sql | docker exec -i mysql-source mysql -uroot -prootpassword123
Get-Content sql\2-Impor.sql | docker exec -i mysql-source mysql -uroot -prootpassword123 --local-infile=1
Get-Content sql\3-Cleaning.sql | docker exec -i mysql-source mysql -uroot -prootpassword123
Get-Content "sql\4-Pengisian ke tabel asli.sql" | docker exec -i mysql-source mysql -uroot -prootpassword123
Get-Content sql\5-Rekonsiliasi.sql | docker exec -i mysql-source mysql -uroot -prootpassword123 -t

# 3. View, Procedure, Trigger, Keamanan (RBAC), dan Event Pemeliharaan
Get-Content sql\7_view_proc_trigger_tx.sql | docker exec -i mysql-source mysql -uroot -prootpassword123
Get-Content sql\8_keamanan_basis_data.sql | docker exec -i mysql-source mysql -uroot -prootpassword123
Get-Content sql\13_pemeliharaan_event.sql | docker exec -i mysql-source mysql -uroot -prootpassword123 -t
```

---

### 4. Buat User `exporter` untuk Monitoring Prometheus & Grafana

Agar `exporter-source` dan `exporter-replica` dapat mengambil metrik dari MySQL, buat user `exporter` dengan password yang sama dengan isi `monitoring/exporter/source.cnf` dan `monitoring/exporter/replica.cnf`:

```powershell
docker exec mysql-source mysql -uroot -prootpassword123 -e "
CREATE USER IF NOT EXISTS 'exporter'@'%' IDENTIFIED BY '<PASSWORD_DI_EXPORTER_CNF>';
GRANT PROCESS, REPLICATION CLIENT, SELECT ON *.* TO 'exporter'@'%';
FLUSH PRIVILEGES;"
```

*(Jika replikasi belum aktif, jalankan perintah yang sama pada `mysql-replica`.)*

---

### 5. Setup Replikasi Source–Replica (Opsional)

Untuk membuat backup snapshot dan mengaktifkan replikasi GTID otomatis antara `mysql-source` dan `mysql-replica`:

```powershell
.\scripts\backup_olist.ps1
.\scripts\setup_dan_uji_replikasi.ps1
```

Verifikasi status replikasi:
```powershell
docker exec mysql-replica mysql -uroot -prootpassword123 -e "SHOW REPLICA STATUS\G" | Select-String "Replica_IO_Running|Replica_SQL_Running|Seconds_Behind_Source"
```
Pastikan `Replica_IO_Running: Yes` dan `Replica_SQL_Running: Yes`.

---

## Akses Dashboard Monitoring & Alerting

Datasource Prometheus, dashboard **MySQL Olist Monitoring**, dan 4 aturan alert (`KoneksiTinggi`, `SlowQueryBertambah`, `ReplikasiTerhenti`, `InstanceMati`) sudah terkonfigurasi otomatis melalui **Grafana Provisioning**.

- **Grafana Dashboard**: http://localhost:3000/d/mysql-olist-monitoring *(login default: `admin` / `admin`)*
- **Grafana Alerting**: http://localhost:3000/alerting/list
- **Prometheus Targets**: http://localhost:9090/targets
- **Prometheus Alerts**: http://localhost:9090/alerts

### Uji Cepat Monitoring & Alerting

1. **Cek pemantauan SQL harian:**
   ```powershell
   Get-Content sql\12_monitoring.sql | docker exec -i mysql-source mysql -uroot -prootpassword123 -t
   ```
2. **Simulasi beban koneksi & pemicu alert `SlowQueryBertambah` (> 5 slow query dalam 5 menit):**
   ```powershell
   1..8 | ForEach-Object { Start-Job { docker exec mysql-source mysql -uroot -prootpassword123 -e "SELECT SLEEP(40);" } } | Out-Null
   ```
   Tunggu 40 detik hingga selesai (bersihkan dengan `Get-Job | Wait-Job | Remove-Job`), lalu tunggu ~30–60 detik. Status `SlowQueryBertambah` akan berubah menjadi **Firing** di Prometheus maupun Grafana Alerting.

---

## Menghentikan Layanan

```powershell
# Hentikan container tanpa menghapus data volume
docker compose down

# Hentikan container DAN hapus seluruh volume data (reset bersih)
docker compose down -v
```
